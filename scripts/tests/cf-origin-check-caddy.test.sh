#!/usr/bin/env bash
# Tests for scripts/cf-origin-check-caddy.sh with a fake selfhost-alert. Run: bash scripts/tests/cf-origin-check-caddy.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; S="$HERE/../cf-origin-check-caddy.sh"
W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT; mkdir -p "$W/bin" "$W/cache"; pass=0; fail=0
ok() { pass=$((pass+1)); echo "ok   - $1"; }; bad() { fail=$((fail+1)); echo "FAIL - $1"; }
printf '#!/usr/bin/env bash\necho "$*" >> "%s/alerts"\n' "$W" > "$W/bin/selfhost-alert"; chmod +x "$W/bin/selfhost-alert"
run() { : > "$W/alerts"; PATH="$W/bin:$PATH" CF_CACHE="$W/cache" CF_CADDYFILE="$W/Caddyfile" bash "$S" >"$W/out" 2>&1; }
printf '10.0.0.0/8\n192.168.0.0/16' > "$W/cache/ips-v4"   # no final newline, like Cloudflare's list
printf '{\n\tservers {\n\t\ttrusted_proxies static 10.0.0.0/8 192.168.0.0/16 2400:cb00::/32\n\t}\n}\n' > "$W/Caddyfile"
run; rc=$?; [[ $rc -eq 0 && ! -s "$W/alerts" ]] && ok "all ranges trusted: quiet" || bad "all ranges trusted: quiet"
printf '{\n\tservers {\n\t\ttrusted_proxies static 10.0.0.0/8\n\t}\n}\n' > "$W/Caddyfile"
run; rc=$?; [[ $rc -eq 1 ]] && grep -q '192.168.0.0/16' "$W/alerts" && ok "a missing range (even the last line) raises an alert naming it" || bad "a missing range raises an alert"
printf 'example.com {\n}\n' > "$W/Caddyfile"
run; rc=$?; [[ $rc -eq 0 && ! -s "$W/alerts" ]] && ok "a Caddyfile without a trusted list: nothing to compare, quiet" || bad "no trusted list: quiet"
echo; echo "$pass passed, $fail failed"; [[ $fail -eq 0 ]]
