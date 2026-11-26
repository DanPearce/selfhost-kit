#!/usr/bin/env bash
# Does the visitor's real address reach the example API when Cloudflare sits in front of the shared Caddy, and can anyone fake it?
# Runs the real chain in containers: client -> front Caddy (built from templates/edge/cloudflare/Caddyfile.example) -> an app Caddy
# -> a stand-in API that echoes the
# X-Forwarded-For it receives. Needs Docker; only touches things named "cfc-". Run: bash scripts/tests/cloudflare-client-ip.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
T="$HERE/../../templates/edge/cloudflare/Caddyfile.example"
SITE="notes.example.com"
W="$(mktemp -d)"; pass=0; fail=0
ok() { pass=$((pass+1)); echo "ok   - $1"; }
bad() { fail=$((fail+1)); echo "FAIL - $1  (got: ${2:-nothing})"; }
is() { if [[ "$2" == "$3" ]]; then ok "$1"; else bad "$1" "$2"; fi; }
prefix="cfc-$(openssl rand -hex 5)"
cleanup() { docker rm -f "$prefix-edge" "$prefix-app" "$prefix-api" "$prefix-cf" "$prefix-stranger" >/dev/null 2>&1; docker network rm "$prefix-public" "$prefix-edge-net" "$prefix-proxy" >/dev/null 2>&1; rm -rf "$W"; }
trap cleanup EXIT

docker network create --subnet 10.214.0.0/24 "$prefix-public" >/dev/null || exit 1   # the internet side
docker network create --subnet 10.215.0.0/24 "$prefix-edge-net" >/dev/null || exit 1 # the shared "edge" network
docker network create --subnet 10.216.0.0/24 "$prefix-proxy" >/dev/null || exit 1    # the app's private proxy network

# From the template keep the global block and the example site; play "Cloudflare" with one test address and serve plain http.
awk -v site="$SITE {" '/^\{$/{g=1} g{print} g&&/^\}$/{g=0; print ""} $0==site{s=1} s&&/^[[:space:]]*tls /{next} s{print} s&&/^\}$/{s=0}' "$T" \
  | sed -E "s#^[[:space:]]*trusted_proxies static .*#    trusted_proxies static 10.214.0.10/32#; s#^$SITE \\{#http://$SITE {#" > "$W/edge.new"
# Today's configuration, for comparison: no global block and a plain reverse_proxy.
printf 'http://%s {\n\treverse_proxy django-notes-web:8000\n}\n' "$SITE" > "$W/edge.today"
printf '{\n\tservers {\n\t\ttrusted_proxies static 10.215.0.0/24\n\t}\n}\n:8000 {\n\treverse_proxy api:8080\n}\n' > "$W/app"
printf ':8080 {\n\trespond "{http.request.header.X-Forwarded-For}"\n}\n' > "$W/api"
grep -q 'header_up X-Forwarded-For {client_ip}' "$W/edge.new" || { echo "the template lost the header rewrite"; exit 1; }

run() { local n="$1" f="$2" net="$3" ip="$4"; docker run -d --name "$n" --network "$net" --ip "$ip" -v "$f:/etc/caddy/Caddyfile:ro" caddy:2-alpine >/dev/null || exit 1; }
run "$prefix-api" "$W/api" "$prefix-proxy" 10.216.0.3;       docker network connect --alias api "$prefix-proxy" "$prefix-api" >/dev/null 2>&1; docker network disconnect "$prefix-proxy" "$prefix-api" >/dev/null; docker network connect --ip 10.216.0.3 --alias api "$prefix-proxy" "$prefix-api" >/dev/null
run "$prefix-app" "$W/app" "$prefix-proxy" 10.216.0.2; docker network connect --ip 10.215.0.3 --alias django-notes-web "$prefix-edge-net" "$prefix-app" >/dev/null
cp "$W/edge.today" "$W/edge"
run "$prefix-edge" "$W/edge" "$prefix-public" 10.214.0.2;    docker network connect --ip 10.215.0.2 "$prefix-edge-net" "$prefix-edge" >/dev/null
for n in cf:10 stranger:20; do docker run -d --name "$prefix-${n%:*}" --network "$prefix-public" --ip "10.214.0.${n#*:}" alpine sleep 600 >/dev/null; docker exec "$prefix-${n%:*}" apk add --no-cache curl >/dev/null; done
sleep 3
ask() { local who="$1"; shift; docker exec "$prefix-$who" curl -s -m 6 -H "Host: $SITE" "$@" http://10.214.0.2/; }
E=10.215.0.2   # the front Caddy's address on the edge network: the API trusts it as the second hop

echo "# today's configuration (the problem)"
is "today: the API is told Cloudflare's address, not the visitor's" "$(ask cf -H 'CF-Connecting-IP: 203.0.113.7' -H 'X-Forwarded-For: 203.0.113.7')" "10.214.0.10, $E"

cat "$W/edge.new" > "$W/edge"     # write into the same file (a bind-mounted single file must keep its inode)
docker exec "$prefix-edge" caddy reload --config /etc/caddy/Caddyfile >/dev/null 2>&1 || { echo "reload failed"; exit 1; }
sleep 2
echo "# new configuration"
is "through Cloudflare: the visitor's address reaches the API" "$(ask cf -H 'CF-Connecting-IP: 203.0.113.7')" "203.0.113.7, $E"
is "through Cloudflare: an address the visitor typed into X-Forwarded-For is thrown away" "$(ask cf -H 'CF-Connecting-IP: 203.0.113.7' -H 'X-Forwarded-For: 192.0.2.4')" "203.0.113.7, $E"
is "two visitors are told apart" "$(ask cf -H 'CF-Connecting-IP: 198.51.100.9')" "198.51.100.9, $E"
is "not Cloudflare: a made-up CF-Connecting-IP is ignored" "$(ask stranger -H 'CF-Connecting-IP: 192.0.2.9')" "10.214.0.20, $E"
is "not Cloudflare: a made-up X-Forwarded-For is ignored" "$(ask stranger -H 'X-Forwarded-For: 192.0.2.9')" "10.214.0.20, $E"
echo; echo "$pass passed, $fail failed"; [[ $fail -eq 0 ]]
