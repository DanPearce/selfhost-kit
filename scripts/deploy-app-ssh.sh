#!/usr/bin/env bash
# Install as /usr/local/bin/deploy-app-ssh. The authorized_keys entry fixes the app.
set -euo pipefail
app=${1:-}
sha=${SSH_ORIGINAL_COMMAND:-}
[[ $# == 1 && "$app" =~ ^[a-z][a-z0-9-]{0,39}$ && "$sha" =~ ^[0-9a-f]{40}$ ]] || {
  echo 'deploy: invalid app or commit' >&2
  exit 64
}
exec sudo -n /usr/local/sbin/deploy-app "$app" "$sha"
