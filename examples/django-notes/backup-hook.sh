#!/usr/bin/env bash
set -euo pipefail
umask 077
destination=$1
stamp=$2
cd /srv/django-notes
docker compose exec -T db sh -c 'exec pg_dump --format=custom -U "$POSTGRES_USER" "$POSTGRES_DB"' </dev/null > "$destination/django-notes-$stamp.dump"
