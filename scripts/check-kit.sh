#!/usr/bin/env bash
# Run the public kit's checks locally as a regular user.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
cd "$root"

for suite in \
  scripts/tests/portfolio-deploy.test.sh \
  scripts/tests/rollback-image.test.sh \
  scripts/tests/save-origin-certs.test.sh \
  scripts/tests/cf-origin-check-caddy.test.sh \
  scripts/tests/cloudflare-client-ip.test.sh \
  scripts/tests/cf-origin-firewall.test.sh \
  scripts/tests/postgres-upgrade.test.sh; do
  printf '\n%s\n' "${suite##*/}"
  bash "$suite"
done
bash scripts/lab.sh recovery-drill
echo 'Selfhost Kit checks passed.'
