#!/usr/bin/env bash
# Run as root. A successful upload updates the freshness marker.
set -euo pipefail
umask 077

remote=${BACKUP_REMOTE:-backup-crypt:}
dir=${BACKUP_DIR:-/var/backups/selfhost-kit}
local_days=${BACKUP_LOCAL_DAYS:-7}
remote_days=${BACKUP_REMOTE_DAYS:-45}
state=${BACKUP_STATE_DIR:-/var/lib/selfhost-backup}
hooks=${BACKUP_HOOKS_DIR:-/etc/selfhost-backup.d}
alert=${BACKUP_ALERT_CMD:-/usr/local/bin/selfhost-alert}
root=${BACKUP_CONFIG_ROOT:-/}
stamp=$(date -u +%Y-%m-%dT%H%M%SZ)
step=setup
run_dir=
marker=

finish() {
  local result=$?
  [[ -z "$run_dir" ]] || rmdir -- "$run_dir" 2>/dev/null || true
  [[ -z "$marker" ]] || rm -f -- "$marker"
  if (( result != 0 )); then
    printf 'backup FAILED at step: %s\n' "$step" >&2
    if [[ -x "$alert" ]]; then
      "$alert" 'Server backup failed' "Check the server backup log. Step: $step." >&2 || true
    fi
  fi
}
trap finish EXIT

[[ "$remote" =~ ^[a-zA-Z0-9_-]+:$ ]] || { echo 'Set a dedicated encrypted rclone remote.' >&2; exit 64; }
if [[ ! "$local_days" =~ ^[1-9][0-9]{0,2}$ || ! "$remote_days" =~ ^[1-9][0-9]{0,2}$ ]]; then
  echo 'Set retention to a whole number of days from 1 to 999.' >&2
  exit 64
fi
step='verify encrypted destination'
rclone listremotes --long | awk -v remote="$remote" '
  $1 == remote && $2 == "crypt" { found = 1 }
  END { exit !found }
' || { echo 'The backup destination must be an rclone crypt remote.' >&2; exit 64; }
mkdir -p -- "$dir" "$state"
exec 9>"$state/backup.lock"
flock -w 300 9
run_dir=$(mktemp -d "$dir/$stamp.XXXXXX")

step='archive server configuration'
files=()
for name in etc/ssh/sshd_config.d/00-selfhost-kit.conf etc/docker/daemon.json \
  etc/fail2ban/jail.d/selfhost-sshd.local etc/apt/apt.conf.d/20auto-upgrades \
  etc/sysctl.d/99-swappiness.conf etc/systemd/journald.conf.d/size.conf \
  etc/fstab srv/edge/compose.yaml srv/edge/Caddyfile; do
  if [[ -f "$root/$name" && ! -L "$root/$name" ]]; then
    files+=("$name")
  fi
done
if (( ${#files[@]} )); then
  tar -czf "$run_dir/server-config.tgz" -C "$root" -- "${files[@]}"
fi

step='run application backup hooks'
for hook in "$hooks"/*.sh; do
  [[ -f "$hook" ]] || continue
  bash "$hook" "$run_dir" "$stamp"
done
compgen -G "$run_dir/*" >/dev/null || { echo 'No backup files were created.' >&2; exit 1; }

step='upload encrypted backup'
rclone copy "$run_dir" "$remote${run_dir##*/}"

step='expire old backups'
rclone delete "$remote" --min-age "${remote_days}d"
find "$dir" -mindepth 1 -maxdepth 1 -type d -name '????-??-??T??????Z.??????' -mmin "+$(( local_days * 1440 ))" \
  -exec rm -rf -- {} +

step='record success'
marker=$(mktemp "$state/.last-success.XXXXXX")
date +%s > "$marker"
mv -f -- "$marker" "$state/last-success"
marker=
echo 'backup ok'
