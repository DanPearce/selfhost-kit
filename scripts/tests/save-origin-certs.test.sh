#!/usr/bin/env bash
# Tests scripts/save-origin-certs.sh with a fake ssh (runs locally), a fake clipboard and throwaway certificates.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; W="$(mktemp -d)"; trap 'rm -rf "$W"' EXIT; mkdir -p "$W/bin" "$W/clips" "$W/srv"; pass=0; fail=0
ok() { pass=$((pass+1)); echo "ok   - $1"; }; bad() { fail=$((fail+1)); echo "FAIL - $1"; }
mk() { openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=t" -addext "subjectAltName=DNS:$2" -keyout "$W/$1.key" -out "$W/$1.pem" 2>/dev/null; }
mk st notes.example.com; mk dp '*.example.net'; mk wide '*.example.org'; mk other notes.example.com
printf '#!/usr/bin/env bash\nbash -c "${@: -1}"\n' > "$W/bin/ssh"
cat > "$W/bin/pbpaste" <<'F'
#!/usr/bin/env bash
n=$(cat "$CLIPS/n" 2>/dev/null || echo 0); n=$((n+1)); echo $n > "$CLIPS/n"; cat "$CLIPS/$n" 2>/dev/null
F
printf '#!/usr/bin/env bash\ncat >/dev/null\necho cleared >> "%s/cleared"\n' "$W" > "$W/bin/pbcopy"; chmod +x "$W/bin/"*
# The clipboard, in order: the command text by mistake, a too-wide certificate, the right one, the certificate again instead of the key,
# a key from another certificate, the right key; then certificate 2 and its key.
i=0; clip() { i=$((i+1)); cat "$1" > "$W/clips/$i"; }
echo "pbpaste | ssh something" > "$W/cmd"
clip "$W/cmd"; clip "$W/wide.pem"; clip "$W/st.pem"; clip "$W/st.pem"; clip "$W/other.key"; clip "$W/st.key"; clip "$W/dp.pem"; clip "$W/dp.key"
yes "" | PATH="$W/bin:$PATH" CLIPS="$W/clips" CERT_DIR="$W/srv" bash "$HERE/../save-origin-certs.sh" fake notes.example.com=notes.example.com "example.net=*.example.net" > "$W/out" 2>&1
grep -q "DONE: every certificate" "$W/out" && ok "finishes after the mistakes are corrected" || bad "finishes"
grep -q "That is not the certificate" "$W/out" && ok "a pasted command is refused" || bad "pasted command refused"
grep -q "must be for exactly notes.example.com" "$W/out" && ok "a wildcard example.org certificate is refused" || bad "wildcard refused"
grep -q "That is not the private key" "$W/out" && ok "the certificate pasted as the key is refused" || bad "cert as key refused"
grep -q "does not belong to this certificate" "$W/out" && ok "a key from another certificate is refused" || bad "wrong key refused"
cmp -s <(openssl x509 -in "$W/srv/notes.example.com.pem" -pubkey -noout) <(openssl pkey -in "$W/srv/notes.example.com.key" -pubout) && ok "pair 1 saved and matching" || bad "pair 1"
cmp -s <(openssl x509 -in "$W/srv/example.net.pem" -pubkey -noout) <(openssl pkey -in "$W/srv/example.net.key" -pubout) && ok "pair 2 saved and matching" || bad "pair 2"
[[ "$(ls -l "$W/srv/notes.example.com.key" | cut -c1-10)" == "-rw-------" ]] && ok "keys are owner-only" || bad "key permissions"
! grep -q "PRIVATE KEY-----" "$W/out" && ok "no key is ever printed" || bad "key printed"
[[ -s "$W/cleared" ]] && ok "clipboard cleared at the end" || bad "clipboard cleared"
[[ -z "$(ls "$W/srv" | grep new || true)" ]] && ok "no half-saved files left" || bad "leftovers"
# running it again after a finished run asks for nothing; after a half-finished one it only asks for what is missing
rm -f "$W/clips/n"; : > "$W/out2"; PATH="$W/bin:$PATH" CLIPS="$W/clips" CERT_DIR="$W/srv" bash "$HERE/../save-origin-certs.sh" fake notes.example.com=notes.example.com "example.net=*.example.net" </dev/null > "$W/out2" 2>&1
[[ $(grep -c "already saved: skipping" "$W/out2") == 2 ]] && grep -q "DONE" "$W/out2" && ok "a second run skips both and asks for nothing" || bad "second run"
rm -f "$W/srv/example.net.key" "$W/clips/"*; cp "$W/dp.pem" "$W/clips/1"; cp "$W/dp.key" "$W/clips/2"
yes "" | PATH="$W/bin:$PATH" CLIPS="$W/clips" CERT_DIR="$W/srv" bash "$HERE/../save-origin-certs.sh" fake notes.example.com=notes.example.com "example.net=*.example.net" > "$W/out3" 2>&1
[[ $(grep -c "already saved: skipping" "$W/out3") == 1 ]] && grep -q "DONE" "$W/out3" && [[ -s "$W/srv/example.net.key" ]] && ok "a half-finished run only asks for the missing certificate" || bad "half-finished run"
# production: one certificate for two names, listed by Cloudflare in either order; a single-name or wildcard one is refused
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=t" -addext "subjectAltName=DNS:www.example.org,DNS:example.org" -keyout "$W/prod.key" -out "$W/prod.pem" 2>/dev/null
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj "/CN=t" -addext "subjectAltName=DNS:example.org" -keyout "$W/one.key" -out "$W/one.pem" 2>/dev/null
rm -rf "$W/clips" "$W/srv"; mkdir -p "$W/clips" "$W/srv"; cp "$W/one.pem" "$W/clips/1"; cp "$W/wide.pem" "$W/clips/2"; cp "$W/prod.pem" "$W/clips/3"; cp "$W/prod.key" "$W/clips/4"
yes "" | PATH="$W/bin:$PATH" CLIPS="$W/clips" CERT_DIR="$W/srv" bash "$HERE/../save-origin-certs.sh" fake 'example.org=example.org,www.example.org' > "$W/out4" 2>&1
[[ $(grep -c "must be for exactly example.org,www.example.org" "$W/out4") == 2 ]] && ok "production: a one-name and a wildcard certificate are refused" || bad "production refusals"
grep -q "DONE" "$W/out4" && [[ -s "$W/srv/example.org.pem" && -s "$W/srv/example.org.key" ]] && [[ ! -e "$W/srv/example.net.pem" ]] && ok "production: the two-name certificate and key are saved, nothing else" || bad "production save"
PATH="$W/bin:$PATH" bash "$HERE/../save-origin-certs.sh" fake 'oops' </dev/null >/dev/null 2>&1; [[ $? == 64 ]] && ok "a badly written certificate argument is refused" || bad "bad argument"

echo; echo "$pass passed, $fail failed"; [[ $fail -eq 0 ]]
