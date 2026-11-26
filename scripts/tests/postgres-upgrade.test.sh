#!/usr/bin/env bash
# Rehearse a logical upgrade with two disposable PostgreSQL containers and volumes.
set -euo pipefail
umask 077
work=$(mktemp -d)
project="kit-pg-$(openssl rand -hex 6)"
old="$project-old"
new="$project-new"

cleanup() {
  docker rm -f "$old" "$new" >/dev/null 2>&1 || true
  docker volume rm "$old" "$new" >/dev/null 2>&1 || true
  rm -rf -- "$work"
}
trap cleanup EXIT

export POSTGRES_USER=kit_upgrade POSTGRES_DB=kit_upgrade
POSTGRES_PASSWORD=$(openssl rand -hex 32)
export POSTGRES_PASSWORD

start_database() {
  local name=$1 image=$2 destination=$3 attempt
  docker volume create "$name" >/dev/null
  docker run -d --name "$name" --network none \
    -e POSTGRES_USER -e POSTGRES_DB -e POSTGRES_PASSWORD \
    -v "$name:$destination" "$image" >/dev/null
  for (( attempt=1; attempt<=60; attempt++ )); do
    if docker exec "$name" pg_isready -h 127.0.0.1 -U "$POSTGRES_USER" -d "$POSTGRES_DB" >/dev/null 2>&1; then
      return 0
    fi
    sleep 1
  done
  echo 'The disposable database did not start.' >&2
  return 1
}

query() {
  docker exec "$1" psql -U "$POSTGRES_USER" -d "$POSTGRES_DB" -At -v ON_ERROR_STOP=1 -c "$2"
}

start_database "$old" postgres:17-bookworm /var/lib/postgresql/data
query "$old" "create table notes (body text not null); insert into notes values ('Upgrade sample');" >/dev/null
docker exec "$old" pg_dump -U "$POSTGRES_USER" -d "$POSTGRES_DB" -Fc >"$work/notes.dump"
start_database "$new" postgres:18-bookworm /var/lib/postgresql
docker exec -i "$new" pg_restore -U "$POSTGRES_USER" -d "$POSTGRES_DB" \
  --single-transaction --exit-on-error --no-owner --no-acl <"$work/notes.dump"

[[ "$(query "$old" 'show server_version_num')" == 17* ]]
[[ "$(query "$new" 'show server_version_num')" == 18* ]]
[[ "$(query "$old" 'select body from notes')" == 'Upgrade sample' ]]
[[ "$(query "$new" 'select body from notes')" == 'Upgrade sample' ]]
echo 'PostgreSQL upgrade drill passed. The sample row was restored into the new database.'
