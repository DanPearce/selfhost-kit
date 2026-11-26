#!/usr/bin/env bash
set -uo pipefail
state_dir=${BACKUP_STATE_DIR:-/var/lib/selfhost-backup}
alert=${BACKUP_ALERT_CMD:-/usr/local/bin/selfhost-alert}
max_age_hours=${BACKUP_MAX_AGE_HOURS:-32}
if [[ ! "$max_age_hours" =~ ^[1-9][0-9]{0,3}$ ]]; then
  echo 'Set the freshness limit to a whole number of hours from 1 to 9999.' >&2
  exit 64
fi
last=
if [[ -r "$state_dir/last-success" ]]; then
  IFS= read -r last < "$state_dir/last-success"
fi
if [[ "$last" =~ ^[1-9][0-9]{0,11}$ ]]; then
  now=$(date +%s)
  age=$(( now - last ))
  if (( age >= 0 && age <= max_age_hours * 3600 )); then
    printf 'backup fresh: last success %s hours ago\n' "$((age / 3600))"
    exit 0
  fi
fi
printf 'backup STALE: no successful backup in the last %s hours\n' "$max_age_hours" >&2
if [[ -x "$alert" ]]; then
  "$alert" 'Backup is stale' 'Check the server backup log and scheduled job.' >&2 || true
fi
exit 1
