#!/usr/bin/env bash
set -euo pipefail

cd /home/runner/agent
state=/home/runner/state
if (( EUID == 0 )); then
  chown runner:runner "$state" _work
  exec runuser -u runner -- "$0" "$@"
fi

umask 077
files=(.runner .credentials .credentials_rsaparams)
if [[ -f "$state/registered" ]]; then
  for file in "${files[@]}"; do
    cp -- "$state/$file" "$file"
  done
else
  [[ -s /run/secrets/registration_token ]] || {
    echo 'A short-lived registration token is needed for the first start.' >&2
    exit 78
  }
  ./config.sh --unattended --url "https://github.com/$RUNNER_REPOSITORY" \
    --token "$(cat /run/secrets/registration_token)" --name "$RUNNER_NAME" \
    --labels "$RUNNER_LABELS" --work _work --replace
  for file in "${files[@]}"; do
    install -m 0600 -- "$file" "$state/$file"
  done
  touch "$state/registered"
fi
exec ./run.sh
