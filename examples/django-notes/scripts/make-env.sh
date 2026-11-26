#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
hostname=${1:-notes.example.com}
[[ "$hostname" =~ ^[a-zA-Z0-9][a-zA-Z0-9.-]+$ ]] || { echo 'Enter a hostname.' >&2; exit 64; }
[[ ! -e db.env && ! -L db.env && ! -e web.env && ! -L web.env ]] || {
  echo 'Environment files already exist.' >&2
  exit 1
}
db_value=$(openssl rand -hex 32)
app_value=$(openssl rand -hex 32)
umask 077
set -C
printf 'POSTGRES_DB=notes\nPOSTGRES_USER=notes\nPOSTGRES_PASSWORD=%s\n' "$db_value" > db.env
printf 'DJANGO_SECRET_KEY=%s\nDJANGO_ALLOWED_HOSTS=%s\n' "$app_value" "$hostname" > web.env
echo 'Created db.env and web.env.'
