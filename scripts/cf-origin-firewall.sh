#!/usr/bin/env bash
# Only Cloudflare may reach the web ports that Docker publishes (80/443). Installed at /usr/local/sbin/cf-origin-firewall.
#
# Usage: cf-origin-firewall apply | remove | status
#
# Why this shape (see docs/guides/12-cloudflare.md):
#  - Docker-published ports bypass ufw, so the rules live in Docker's DOCKER-USER chain.
#  - They match ONLY new inbound connections arriving on the internet-facing interface (-i), in the ORIGINAL direction. Without both,
#    a rule on "port 80/443" also drops containers' own outgoing connections (or their replies) and container-to-container traffic.
#  - The ORIGINAL destination port is matched (the packet has already been redirected to the container when it reaches this chain).
#  - UDP 443 (HTTP/3) from the internet is dropped: Cloudflare talks to the origin over TCP.
#  - SSH is not touched at all (it does not pass through this chain), so this cannot lock you out.
#  - The new list is built in a second chain and swapped in, so there is no moment with the ports open or everything blocked.
#  - If the list cannot be downloaded, the last good copy is used; if there is none, nothing changes.
set -euo pipefail

URL4="${CF_IPV4_URL:-https://www.cloudflare.com/ips-v4}"
CACHE="${CF_CACHE:-/var/lib/cf-origin}"
MIN_RANGES="${CF_MIN_RANGES:-10}"
CHAIN="CF-ORIGIN"
TAG="cf-origin"
IPT="${CF_IPTABLES:-iptables}"
IFACE="${CF_IFACE:-$(ip -4 route show default 2>/dev/null | awk '{print $5; exit}')}"

log() { printf '%s cf-origin: %s\n' "$(date -u +%FT%TZ)" "$*"; }
die() { log "ERROR: $*" >&2; exit 1; }

[[ "${1:-}" =~ ^(apply|remove|status)$ ]] || { echo "usage: cf-origin-firewall apply|remove|status" >&2; exit 64; }
$IPT -nL DOCKER-USER >/dev/null 2>&1 || die "no DOCKER-USER chain: is Docker running?"

# A usable list: enough lines, every one an IPv4 range of /8 or narrower (so "0.0.0.0/0" or rubbish can never open the ports).
valid_list() {
  local f="$1" n=0 line
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%$'\r'}"
    [[ -z "$line" ]] && continue
    [[ "$line" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}/([0-9]{1,2})$ ]] || return 1
    (( 10#${BASH_REMATCH[2]} >= 8 && 10#${BASH_REMATCH[2]} <= 32 )) || return 1
    n=$((n+1))
  done < "$f"
  (( n >= MIN_RANGES ))
}

our_rules() { $IPT -S DOCKER-USER | grep -E -- "--comment \"?${TAG}\"?( |$)" || true; }

delete_rules() { # delete the rules given on stdin ("-A DOCKER-USER ..." lines)
  local rule parts
  while IFS= read -r rule; do
    [[ -n "$rule" ]] || continue
    rule="${rule//\"/}"
    read -r -a parts <<< "${rule/#-A /-D }"
    $IPT "${parts[@]}"
  done
}

drop_chain() { if $IPT -nL "$1" >/dev/null 2>&1; then $IPT -F "$1"; $IPT -X "$1"; fi; }
drop_stale_chains() { # every CF-ORIGIN chain except the one named (earlier version, or left by an interrupted run)
  local c
  for c in $($IPT -S | awk -v p="$CHAIN" '$1=="-N" && index($2,p)==1 {print $2}'); do
    [[ "$c" == "${1:-}" ]] || drop_chain "$c"
  done
}

case "$1" in
  status)
    echo "interface: ${IFACE:-unknown}"
    our_rules
    $IPT -nvL "$CHAIN" 2>/dev/null || echo "chain $CHAIN is not present (the ports are NOT restricted)"
    ;;

  remove)
    our_rules | delete_rules
    drop_stale_chains
    log "removed: ports 80 and 443 are open to everyone again"
    ;;

  apply)
    [[ -n "$IFACE" ]] || die "cannot tell which interface faces the internet; set CF_IFACE"
    mkdir -p "$CACHE"
    tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
    if curl -fsS --max-time 30 "$URL4" -o "$tmp" && valid_list "$tmp"; then
      cp "$tmp" "$CACHE/ips-v4"
    else
      [[ -s "$CACHE/ips-v4" ]] && valid_list "$CACHE/ips-v4" || die "no usable Cloudflare list and no earlier copy: nothing changed"
      log "WARNING: could not fetch a usable list; using the last good copy"
    fi

    new="$CHAIN-$$"
    $IPT -N "$new"
    count=0
    while IFS= read -r cidr || [[ -n "$cidr" ]]; do   # the "|| -n" keeps the last line: Cloudflare's list has no final newline
      cidr="${cidr%$'\r'}"
      [[ -n "$cidr" ]] || continue
      $IPT -A "$new" -s "$cidr" -j RETURN
      count=$((count+1))
    done < "$CACHE/ips-v4"
    $IPT -A "$new" -j DROP

    old="$(our_rules)"
    # New rules go in first (at the top), then the old ones are removed, so the ports are never unprotected in between.
    for port in 80 443; do
      $IPT -I DOCKER-USER 1 -i "$IFACE" -p tcp -m conntrack --ctorigdstport "$port" --ctdir ORIGINAL -m comment --comment "$TAG" -j "$new"
    done
    $IPT -I DOCKER-USER 1 -i "$IFACE" -p udp -m conntrack --ctorigdstport 443 --ctdir ORIGINAL -m comment --comment "$TAG" -j DROP
    printf '%s\n' "$old" | delete_rules   # deletes one copy of each earlier rule (an identical UDP rule leaves the new copy)
    drop_stale_chains "$new"
    $IPT -E "$new" "$CHAIN"     # renaming keeps the jumps pointing at it
    log "applied: $count Cloudflare ranges may reach 80/443 on $IFACE; everyone else is dropped"
    if ss -ltn 2>/dev/null | grep -qE '\[::\]:(80|443) '; then log "WARNING: something also listens on IPv6 80/443, which these IPv4 rules do not cover"; fi
    ;;
esac
