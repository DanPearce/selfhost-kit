#!/usr/bin/env bash
# Read-only checks for a server set up with the kit. Prints no host data.
set -uo pipefail
export LC_ALL=C

if [[ $# -ne 0 || $EUID -ne 0 ]]; then
  echo 'Usage: sudo bash scripts/selfhost-doctor.sh' >&2
  exit 64
fi

failures=0
check() {
  local label=$1
  shift
  if "$@" >/dev/null 2>&1; then
    printf 'OK   %s\n' "$label"
  else
    printf 'FAIL %s\n' "$label"
    failures=$((failures + 1))
  fi
}

ssh_policy() {
  local effective line
  sshd -t && effective=$(sshd -T) || return 1
  for line in 'permitrootlogin no' 'passwordauthentication no' 'kbdinteractiveauthentication no' 'pubkeyauthentication yes'; do
    grep -Fxq "$line" <<< "$effective" || return 1
  done
}

firewall_active() {
  local status
  status=$(ufw status verbose) || return 1
  grep -Fxq 'Status: active' <<< "$status" &&
    grep -Eq '^Default: deny \(incoming\), allow \(outgoing\)' <<< "$status"
}

edge_binding() {
  local binding
  binding=$(docker network inspect edge --format '{{index .Options "com.docker.network.bridge.host_binding_ipv4"}}') || return 1
  [[ "$binding" == 127.0.0.1 ]]
}

published_ports() {
  local containers container metadata project service host
  containers=$(docker ps -q) || return 1
  for container in $containers; do
    metadata=$(docker inspect --format '{{println (index .Config.Labels "com.docker.compose.project") (index .Config.Labels "com.docker.compose.service")}}{{range .NetworkSettings.Ports}}{{range .}}{{println .HostIp}}{{end}}{{end}}' "$container") ||
      return 1
    {
      read -r project service
      if [[ "$project" == edge && "$service" == caddy ]]; then
        continue
      fi
      while IFS= read -r host; do
        case "$host" in
          127.*|::1) ;;
          *) return 1 ;;
        esac
      done
    } <<< "$metadata"
  done
}

disk_space() {
  df -P / /var/lib/docker | awk 'NR > 1 {seen=1; if ($5+0 >= 90) full=1} END {exit !seen || full}'
}

check 'Debian 13' grep -Eq '^VERSION_ID="?13"?$' /etc/os-release
check 'SSH service active' systemctl is-active --quiet ssh
check 'SSH configured for key-only access' ssh_policy
check 'UFW active with default-deny ingress' firewall_active
check 'Fail2ban SSH jail active' fail2ban-client status sshd
check 'Docker service active' systemctl is-active --quiet docker
check 'Docker Compose available' docker compose version
check 'Shared edge bridge defaults to loopback publishing' edge_binding
check 'Published ports outside shared Caddy bind to loopback' published_ports
check 'Filesystem usage below 90 percent' disk_space

if [[ -x /usr/local/sbin/selfhost-backup-check ]]; then
  check 'Recent successful backup' env BACKUP_ALERT_CMD=/dev/null /usr/local/sbin/selfhost-backup-check
else
  echo 'SKIP Backup freshness check is not installed'
fi

printf '%s failed checks\n' "$failures"
(( failures == 0 ))
