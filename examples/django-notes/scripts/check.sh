#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
image="selfhost-notes-check:$(openssl rand -hex 6)"
trap 'docker image rm "$image" >/dev/null 2>&1 || true' EXIT
docker build -t "$image" .
export DJANGO_SECRET_KEY=$(openssl rand -hex 32)
export POSTGRES_PASSWORD=$(openssl rand -hex 32)
export POSTGRES_DB=notes POSTGRES_USER=notes
docker run --rm --network none -e DJANGO_SECRET_KEY -e POSTGRES_PASSWORD -e POSTGRES_DB -e POSTGRES_USER "$image" python manage.py check
