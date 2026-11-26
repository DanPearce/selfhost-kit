#!/usr/bin/env bash
# A local lab and a recovery rehearsal built from the kit's example apps.
set -euo pipefail
umask 077
root=$(cd "$(dirname "$0")/.." && pwd)
state="$root/.selfhost-lab"
mode=${1:-start}
[[ $# -le 1 ]] || { echo 'Usage: bash scripts/lab.sh [start|check|stop|recovery-drill]' >&2; exit 64; }

stack() {
  local part=$1
  shift
  EDGE_NETWORK="$project-edge" docker compose -p "$project-$part" -f "$work/$part/compose.yaml" "$@"
}

select_lab() {
  work=$1
  [[ -d "$work" && ! -L "$work" && -f "$work/project" && ! -L "$work/project" ]] || return 1
  IFS= read -r project < "$work/project"
  [[ "$project" =~ ^kit-lab-[0-9a-f]{12}$ ]]
}

prepare_lab() {
  work=$1
  mkdir -- "$work"
  project="kit-lab-$(openssl rand -hex 6)"
  printf '%s\n' "$project" > "$work/project"
  mkdir -p "$work/static" "$work/notes/scripts" "$work/notes/notes/migrations" "$work/proxy"
  cp "$root/examples/static-site/"{.dockerignore,compose.yaml,Dockerfile,Caddyfile,index.html} "$work/static/"
  cp "$root/examples/django-notes/"{.dockerignore,compose.yaml,Dockerfile,manage.py,requirements.txt} "$work/notes/"
  cp "$root/examples/django-notes/scripts/make-env.sh" "$work/notes/scripts/"
  cp "$root/examples/django-notes/notes/"*.py "$work/notes/notes/"
  cp "$root/examples/django-notes/notes/migrations/"*.py "$work/notes/notes/migrations/"
  cp "$root/examples/lab/"{compose.yaml,Caddyfile} "$work/proxy/"
  chmod -R a+rX "$work/static" "$work/notes" "$work/proxy"
  bash "$work/notes/scripts/make-env.sh" notes.example.com
  docker network create "$project-edge" >/dev/null
}

stop_lab() {
  stack proxy down --volumes --rmi local &&
  stack notes down --volumes --rmi local &&
  stack static down --volumes --rmi local &&
  { ! docker network inspect "$project-edge" >/dev/null 2>&1 || docker network rm "$project-edge"; } &&
  rm -rf -- "$work"
}

start_database() {
  stack notes up -d --wait db
}

start_apps() {
  stack static up -d --build web &&
  stack notes up -d --no-build web &&
  stack proxy up -d --wait caddy
}

check_lab() {
  local address response
  address=$(stack proxy port caddy 80)
  [[ "$address" =~ ^127[.]0[.]0[.]1:[0-9]+$ ]] || return 1
  base_url="http://$address"
  response=$(curl -fsS --retry 8 --retry-connrefused --retry-delay 1 --max-time 5 "$base_url/notes/health/")
  [[ "$response" == *'"status": "ready"'* ]] || return 1
  response=$(curl -fsS --max-time 5 "$base_url/")
  [[ "$response" == *'Selfhost Kit static example'* ]] || return 1
  response=$(curl -fsS --max-time 5 "$base_url/notes/")
  [[ "$response" == *'Selfhost Kit notes example'* ]] || return 1
  [[ "$(docker inspect --format '{{len .HostConfig.PortBindings}}' "$(stack notes ps --quiet db)")" == 0 ]]
}

# The off-site stand-in shares no project files, services or database volumes.
vault() {
  docker run --rm --network none --user "$(id -u):$(id -g)" --env HOME=/vault \
    -v "$drill/vault:/vault" rclone/rclone:1.76.0 --config /vault/rclone.conf "$@"
}

cleanup_drill() {
  local result=$?
  for candidate in "$drill/primary" "$drill/replacement"; do
    if select_lab "$candidate"; then
      stop_lab >/dev/null 2>&1 || { echo 'Recovery lab cleanup failed.' >&2; return 1; }
    fi
  done
  rm -rf -- "$drill"
  return "$result"
}

case "$mode" in
  start)
    if [[ -e "$state" || -L "$state" ]]; then
      select_lab "$state" && check_lab || {
        echo 'The lab already has local state. Run the stop command before starting it again.' >&2
        exit 1
      }
    else
      prepare_lab "$state"
      start_database
      stack notes build web
      stack notes run --rm --no-deps -T web python manage.py migrate --noinput </dev/null
      stack notes exec -T db psql -U notes -d notes -v ON_ERROR_STOP=1 \
        -c "insert into notes_note (text) values ('Sample note')" </dev/null >/dev/null
      start_apps
      check_lab
    fi
    printf 'Lab ready at %s/ and %s/notes/\n' "$base_url" "$base_url"
    ;;
  check)
    select_lab "$state" && check_lab || { echo 'Start the lab and check its output.' >&2; exit 1; }
    echo 'Both sites respond through Caddy. PostgreSQL has no published port.'
    ;;
  stop)
    if [[ ! -e "$state" && ! -L "$state" ]]; then
      echo 'The lab is already stopped.'
    else
      select_lab "$state" || { echo 'This is not a recognised lab directory.' >&2; exit 1; }
      stop_lab
      echo 'Lab stopped. Sample data and generated credentials were removed.'
    fi
    ;;
  recovery-drill)
    drill=$(mktemp -d "${TMPDIR:-/tmp}/kit-recovery.XXXXXX")
    trap cleanup_drill EXIT
    mkdir "$drill/vault"
    obscure=$(vault obscure "$(openssl rand -hex 32)")
    printf '[backup-crypt]\ntype = crypt\nremote = /vault/encrypted\npassword = %s\n' "$obscure" > "$drill/vault/rclone.conf"
    prepare_lab "$drill/primary"
    start_database
    stack notes build web
    stack notes run --rm --no-deps -T web python manage.py migrate --noinput </dev/null
    stack notes exec -T db psql -U notes -d notes -v ON_ERROR_STOP=1 \
      -c "insert into notes_note (text) values ('Recovery sample')" </dev/null >/dev/null
    stack notes exec -T db pg_dump -U notes -d notes -Fc </dev/null > "$drill/vault/notes.dump"
    vault copyto /vault/notes.dump backup-crypt:notes.dump
    rm -- "$drill/vault/notes.dump"
    stop_lab

    started=$SECONDS
    prepare_lab "$drill/replacement"
    start_database
    vault copyto backup-crypt:notes.dump /vault/restored.dump
    stack notes exec -T db pg_restore -U notes -d notes --exit-on-error --no-owner --no-acl < "$drill/vault/restored.dump"
    [[ "$(stack notes exec -T db psql -U notes -d notes -Atc 'select text from notes_note' </dev/null)" == 'Recovery sample' ]]
    stack notes build web
    start_apps
    check_lab
    [[ "$(curl -fsS --max-time 5 "$base_url/notes/")" == *'Recovery sample'* ]]
    printf 'Recovery drill passed in %s seconds. Both apps and the sample note were recovered.\n' "$(( SECONDS - started ))"
    ;;
  *) echo 'Usage: bash scripts/lab.sh [start|check|stop|recovery-drill]' >&2; exit 64 ;;
esac
