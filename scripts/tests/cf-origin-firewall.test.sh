#!/usr/bin/env bash
# End-to-end test of scripts/cf-origin-firewall.sh against real Docker networking. Needs Docker (privileged containers) on the machine
# running it; creates and removes only containers and a network whose names start with "cft-". Run: bash scripts/tests/cf-origin-firewall.test.sh
#
# Topology: "cft-origin" is a throwaway Docker host (Docker-in-Docker) that publishes ports 80/443 like the real server; "cft-cf" plays
# Cloudflare (its address is on the allow list), "cft-stranger" is everyone else, "cft-internet" is an outside web server.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
pass=0; fail=0
ok() { pass=$((pass+1)); echo "ok   - $1"; }
bad() { fail=$((fail+1)); echo "FAIL - $1"; }
check() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then ok "$name"; else bad "$name"; fi; }
nope() { local name="$1"; shift; if "$@" >/dev/null 2>&1; then bad "$name"; else ok "$name"; fi; }

prefix="cft-$(openssl rand -hex 5)"
cleanup() { docker rm -fv "$prefix-origin" "$prefix-cf" "$prefix-stranger" "$prefix-internet" >/dev/null 2>&1; docker network rm "$prefix" >/dev/null 2>&1; }
trap cleanup EXIT

docker network create --subnet 10.213.0.0/24 "$prefix" >/dev/null || exit 1
docker run -d --name "$prefix-origin" --privileged --network "$prefix" --ip 10.213.0.2 -e DOCKER_TLS_CERTDIR= docker:29-dind >/dev/null || exit 1
docker run -d --name "$prefix-internet" --network "$prefix" --ip 10.213.0.30 nginx:alpine >/dev/null || exit 1
for n in cf:10 stranger:20; do
  docker run -d --name "$prefix-${n%:*}" --network "$prefix" --ip "10.213.0.${n#*:}" alpine sleep 900 >/dev/null || exit 1
  docker exec "$prefix-${n%:*}" apk add --no-cache curl socat >/dev/null || exit 1
done
o() { docker exec "$prefix-origin" "$@"; }
for _ in $(seq 1 60); do o docker info >/dev/null 2>&1 && break; sleep 1; done
o apk add --no-cache bash curl iproute2 >/dev/null || exit 1
o docker network create app >/dev/null || exit 1
o docker run -d --name web --network app -p 0.0.0.0:80:80 -p 0.0.0.0:443:80 nginx:alpine >/dev/null || exit 1
o docker run -d --name udp --network app -p 0.0.0.0:443:443/udp python:3-alpine python -c 'import socket
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.bind(("", 443))
while True:
    data, who = s.recvfrom(100)
    s.sendto(data, who)' >/dev/null || exit 1
o docker run -d --name second --network app alpine sleep 900 >/dev/null || exit 1
docker cp "$HERE/../cf-origin-firewall.sh" "$prefix-origin":/usr/local/sbin/cf-origin-firewall >/dev/null || exit 1
o mkdir -p /t
# Cloudflare's real list has NO newline after its last line: the "Cloudflare" client is deliberately that last line.
o sh -c "printf '198.51.100.0/24\n10.213.0.10/32' > /t/ips-v4"
fw() { o env CF_IPV4_URL="${URL:-file:///t/ips-v4}" CF_MIN_RANGES=1 CF_CACHE="${CACHE:-/t/cache}" bash /usr/local/sbin/cf-origin-firewall "$@"; }

http() { docker exec "$prefix-$1" curl -fs -m 4 -o /dev/null "http://10.213.0.2:$2/"; }
udp() { docker exec "$prefix-$1" sh -c 'echo udp-ok | timeout 5 socat -t3 - UDP4:10.213.0.2:443' | grep -q udp-ok; }  # the server echoes it back
outbound() { o docker exec second wget -q -T 4 -O /dev/null http://10.213.0.30/; }
between() { o docker exec second wget -q -T 4 -O /dev/null http://web/; }

sleep 3
echo "# before: everything is reachable"
check "stranger reaches port 80"  http stranger 80
check "stranger reaches port 443" http stranger 443
check "stranger reaches UDP 443"  udp stranger
check "stranger reaches UDP 443 a second time (the test server answers repeatedly)" udp stranger
check "containers can call out on port 80" outbound
check "containers can call each other on port 80" between

echo "# the rule from the original plan (no interface, no direction) breaks outgoing traffic"
o sh -c 'iptables -N BAD && iptables -A BAD -s 10.213.0.10/32 -j RETURN && iptables -A BAD -j DROP && iptables -I DOCKER-USER -p tcp -m multiport --dports 80,443 -j BAD'
nope "original rule: containers can no longer call out" outbound
o sh -c 'iptables -D DOCKER-USER -p tcp -m multiport --dports 80,443 -j BAD && iptables -F BAD && iptables -X BAD'

echo "# apply"
check "apply succeeds" fw apply
check "Cloudflare (last line of the list) reaches 80"  http cf 80
check "Cloudflare reaches 443" http cf 443
nope  "stranger is blocked on 80"  http stranger 80
nope  "stranger is blocked on 443" http stranger 443
nope  "stranger is blocked on UDP 443" udp stranger
check "containers can still call out on port 80" outbound
check "containers can still call each other on port 80" between

echo "# applying again changes nothing"
check "second apply succeeds" fw apply
check "exactly three rules" test "$(o sh -c 'iptables -S DOCKER-USER | grep -c cf-origin')" = 3
check "exactly one chain" test "$(o sh -c 'iptables -S | grep -c "^-N CF-ORIGIN"')" = 1
check "Cloudflare still reaches 80" http cf 80
nope  "stranger still blocked" http stranger 80

echo "# bad or missing lists never open or break anything"
o sh -c "printf '0.0.0.0/0\n' > /t/evil"
URL=file:///t/evil check "a list that would allow everyone is rejected (last good copy used)" fw apply
nope  "stranger still blocked after the bad list" http stranger 80
URL=file:///t/missing check "an unreachable list falls back to the last good copy" fw apply
check "Cloudflare still reaches 80 after the fallback" http cf 80
URL=file:///t/evil CACHE=/t/empty nope "with no earlier copy, a bad list fails" fw apply
nope  "and the rules are left as they were" http stranger 80

echo "# remove"
check "remove succeeds" fw remove
check "stranger reaches 80 again" http stranger 80
check "stranger reaches UDP 443 again" udp stranger
check "no rules or chains left" test "$(o sh -c 'iptables -S | grep -c -e cf-origin -e CF-ORIGIN || true')" = 0

echo; echo "$pass passed, $fail failed"; [[ $fail -eq 0 ]]
