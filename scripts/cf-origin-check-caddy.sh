#!/usr/bin/env bash
# Emails if Cloudflare has published an address range that the front Caddy does not trust yet (installed as
# /usr/local/sbin/cf-origin-check-caddy; run after each firewall refresh). The firewall updates itself; the Caddy list is changed by hand.
set -uo pipefail
CACHE="${CF_CACHE:-/var/lib/cf-origin}"
CADDYFILE="${CF_CADDYFILE:-/srv/edge/Caddyfile}"
[[ -s "$CACHE/ips-v4" && -r "$CADDYFILE" ]] || exit 0
line="$(grep -E '^[[:space:]]*trusted_proxies static ' "$CADDYFILE" | head -1)"
[[ -n "$line" ]] || exit 0
missing=""
while IFS= read -r cidr || [[ -n "$cidr" ]]; do
  cidr="${cidr%$'\r'}"
  [[ -z "$cidr" ]] && continue
  [[ " $line " == *" $cidr "* ]] || missing="$missing $cidr"
done < "$CACHE/ips-v4"
if [[ -n "$missing" ]]; then
  echo "cf-origin: ranges missing from $CADDYFILE:$missing"
  selfhost-alert "Cloudflare ranges changed" "Add these to trusted_proxies in $CADDYFILE and reload Caddy:$missing" || true
  exit 1
fi
