#!/usr/bin/env bash
# Run on the Mac. Walks through saving Cloudflare Origin certificates from the clipboard onto the server, one box at a time.
# Nothing secret is ever printed; the text goes straight from the clipboard to the server over SSH. Guide: docs/guides/12-cloudflare.md.
# Usage: bash save-origin-certs.sh ssh-alias file=hostname[,hostname...] [more specifications]
set -uo pipefail
if [[ $# -lt 2 || ! "${1:-}" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]*$ ]]; then
  echo 'Usage: save-origin-certs.sh ssh-alias file=host[,host...] [more specifications]' >&2
  exit 64
fi
HOST=$1
shift
SPECS=("$@")
for spec in "${SPECS[@]}"; do
  [[ "$spec" =~ ^[a-z0-9][a-z0-9.-]*=[a-z0-9.*,-]+$ ]] || { echo "Each certificate is written as  file=hostname[,hostname]  (got: $spec)"; exit 64; }
done
DIR="${CERT_DIR:-/srv/edge/certs}"
[[ "$DIR" =~ ^/[a-zA-Z0-9./_-]+$ ]] || { echo 'Invalid certificate directory.' >&2; exit 64; }
remote() { ssh -o BatchMode=yes -o StrictHostKeyChecking=yes "$HOST" "$1"; }

remote "mkdir -p -m 700 '$DIR'" || { echo "Cannot reach the server. First run:  ssh-add --apple-use-keychain ~/.ssh/$HOST"; exit 1; }

ask() { # ask <box name> : wait for the person to copy the box
  printf '\n>>> In Cloudflare, click the COPY button on the "%s" box.\n>>> Then come back here and press Enter (type q then Enter to stop): ' "$1"
  local answer; read -r answer || exit 1
  [[ "$answer" == q ]] && { echo "Stopped. Nothing on the live sites has changed."; exit 0; }
  CLIP="$(pbpaste)"
}

sorted_names() { printf '%s\n' "$1" | tr ',' '\n' | sed 's/^/DNS:/' | LC_ALL=C sort | paste -sd, -; }

save_cert() { # save_cert <file name> <hostname[,hostname]> : accepted only if it covers exactly these names
  local want; want="$(sorted_names "$2")"
  while true; do
    ask "Origin Certificate"
    case "$CLIP" in
      "-----BEGIN CERTIFICATE-----"*) ;;
      *) echo "That is not the certificate (the clipboard holds something else). Copy the box again."; continue ;;
    esac
    if printf '%s\n' "$CLIP" | remote "cd '$DIR' && cat > '$1.pem.new' && names=\$(openssl x509 -in '$1.pem.new' -noout -ext subjectAltName | tail -1 | tr -d ' ' | tr ',' '\n' | LC_ALL=C sort | paste -sd, -) && [ \"\$names\" = '$want' ] && mv '$1.pem.new' '$1.pem' || { echo \"This certificate is for: \$names\"; rm -f '$1.pem.new'; exit 1; }"; then
      echo "    saved the certificate for $2"; return
    fi
    echo "It must be for exactly $2 (nothing else). In Cloudflare create a new certificate with only those hostnames, then copy it."
  done
}

save_key() { # save_key <file name> : the key must belong to the certificate just saved
  while true; do
    ask "Private Key"
    case "$CLIP" in
      "-----BEGIN"*"PRIVATE KEY-----"*) ;;
      *) echo "That is not the private key (the clipboard holds something else). Copy the box again."; continue ;;
    esac
    if printf '%s\n' "$CLIP" | remote "umask 077; cd '$DIR' && cat > '$1.key.new' && a=\$(openssl x509 -in '$1.pem' -pubkey -noout) && b=\$(openssl pkey -in '$1.key.new' -pubout 2>/dev/null) && [ \"\$a\" = \"\$b\" ] && mv '$1.key.new' '$1.key' && chmod 600 '$1.key' || { rm -f '$1.key.new'; exit 1; }"; then
      echo "    saved the private key, and it matches the certificate"; return
    fi
    echo "That key does not belong to this certificate. Copy the Private Key box from the SAME page. (If that page is closed, press q, start again and create a new certificate.)"
  done
}

ready() { # ready <file name>: is this certificate already saved with its matching key?
  remote "cd '$DIR' 2>/dev/null && a=\$(openssl x509 -in '$1.pem' -pubkey -noout 2>/dev/null) && b=\$(openssl pkey -in '$1.key' -pubout 2>/dev/null) && [ -n \"\$a\" ] && [ \"\$a\" = \"\$b\" ]"
}

zone_of() { local n="${1#\*.}"; if [[ "$n" == *.co.uk ]]; then echo "$n" | awk -F. '{print $(NF-2)"."$(NF-1)"."$NF}'; else echo "$n" | awk -F. '{print $(NF-1)"."$NF}'; fi; }

i=0
for spec in "${SPECS[@]}"; do
  i=$((i+1)); file="${spec%%=*}"; names="${spec#*=}"
  echo
  echo "=== Certificate $i of ${#SPECS[@]}: $names ==="
  if ready "$file"; then echo "    already saved: skipping."; continue; fi
  echo "In Cloudflare: open the domain $(zone_of "${names%%,*}"), SSL/TLS, Origin Server, Create Certificate."
  echo "In the hostnames box leave ONLY:  ${names//,/  and  }    Choose a validity period and click Create."
  echo "(If you created it already but closed the page, the private key cannot be shown again: revoke it and create a new one.)"
  save_cert "$file" "$names"
  save_key "$file"
done

pbcopy < /dev/null
echo
echo "DONE: every certificate is on the server and matches its key. The clipboard has been cleared."
echo "The live sites have not changed yet."
