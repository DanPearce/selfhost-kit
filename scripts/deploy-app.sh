#!/usr/bin/env bash
# Install as /usr/local/sbin/deploy-app. See docs/guides/11-auto-deploy.md.
set -uo pipefail
umask 077

app=${1:-}
sha=${2:-}
[[ $# == 2 && "$app" =~ ^[a-z][a-z0-9-]{0,39}$ && "$sha" =~ ^[0-9a-f]{40}$ ]] || {
  echo 'deploy: invalid app or commit' >&2
  exit 64
}

config=/etc/selfhost-kit/deploy-apps.conf
srv=/srv
log=/var/log/deploy-app.log
lock=/run/lock/selfhost-kit
backup=/usr/local/sbin/selfhost-backup
alert=/usr/local/bin/selfhost-alert
# The test harness runs unprivileged against temporary files and stub commands.
if (( EUID != 0 )); then
  config=${SELFHOST_TEST_CONFIG:?}
  srv=${SELFHOST_TEST_SRV:?}
  log=${SELFHOST_TEST_LOG:?}
  lock=${SELFHOST_TEST_LOCK:?}
  backup=${SELFHOST_TEST_BACKUP:?}
  alert=${SELFHOST_TEST_ALERT:?}
fi

exec 3>&2
status() { printf 'deploy: %s\n' "$1" >&3; }
stop() { status "$1"; exit "${2:-1}"; }

# The caller receives only status messages. Tools and detailed errors go to the log.
{ exec 4>>"$log"; } 2>/dev/null || stop 'could not open server log'
exec >&4 2>&1
exec 4>&-
detail() { printf '%s %s %s\n' "$(date -u +%FT%TZ)" "$app" "$1"; }

[[ -f "$config" && ! -L "$config" && -O "$config" ]] || stop 'deploy configuration unavailable'
if (( EUID == 0 )); then
  permissions=$(stat -c %a -- "$config") || stop 'deploy configuration unavailable'
  [[ "$permissions" == 600 ]] || stop 'deploy configuration permissions are unsafe'
fi

repo=
while IFS='|' read -r name repo_field url_field kind_field extra || [[ -n "$name" ]]; do
  [[ "$name" == "$app" ]] || continue
  [[ -z "$repo" && -z "$extra" &&
     "$repo_field" =~ ^[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9][A-Za-z0-9_.-]*$ &&
     "$url_field" =~ ^https://[a-zA-Z0-9.-]+([:/][^[:space:]]*)?$ &&
     "$kind_field" =~ ^(static|django)$ ]] || stop 'invalid app configuration'
  repo=$repo_field
  url=$url_field
  kind=$kind_field
done < "$config"
[[ -n "$repo" ]] || stop 'unknown app' 64

if [[ ! -d "$srv/$app" || -L "$srv/$app" || ! -O "$srv/$app" ]]; then
  detail "App directory unavailable or unsafe: $srv/$app"
  stop 'app directory unavailable' 66
fi
mkdir -p "$lock" && exec 9>"$lock/$app.lock" || stop 'could not open deploy lock'
flock -w 900 9 || stop 'another deploy is still running' 75

git_url="https://github.com/$repo.git"
head=$(git ls-remote --exit-code "$git_url" refs/heads/main) || stop 'could not read the tip of main' 69
read -r tip ref <<< "$head"
[[ "$tip" =~ ^[0-9a-f]{40}$ && "$ref" == refs/heads/main ]] || stop 'could not read the tip of main' 69
[[ "$tip" == "$sha" ]] || { status 'skipped: commit is no longer the tip of main'; exit 0; }

cd "$srv/$app" || stop 'app directory unavailable' 66
[[ ! -L .env && ( ! -e .env || ( -f .env && -O .env ) ) ]] || stop 'unsafe build state file'
touch .env && chmod 600 .env || stop 'could not prepare build state'
prefix="$git_url#"
previous=$(sed -n 's/^APP_BUILD_CONTEXT=//p' .env | tail -n 1) || stop 'could not read build state'
if [[ -n "$previous" ]]; then
  previous_sha=${previous#"$prefix"}
  [[ "$previous" == "$prefix"* && "$previous_sha" =~ ^[0-9a-f]{40}$ ]] || stop 'previous build state is invalid'
fi

set_context() {
  local value=$1 temp
  temp=$(mktemp .env.XXXXXX) || return 1
  if awk '!/^APP_BUILD_CONTEXT=/' .env > "$temp" &&
     { [[ -z "$value" ]] || printf 'APP_BUILD_CONTEXT=%s\n' "$value" >> "$temp"; } &&
     mv -f -- "$temp" .env; then
    return 0
  fi
  rm -f -- "$temp"
  return 1
}

web_image_name() {
  local name
  name=$(docker compose config --images web) || return 1
  [[ -n "$name" && "$name" != *[[:space:]@]* ]] || return 1
  printf '%s\n' "$name"
}

web_container_image() {
  local container
  container=$(docker compose ps "$@" --quiet web) || return 1
  [[ -n "$container" && "$container" != *[[:space:]]* ]] || return 1
  docker inspect --format '{{.Image}}' "$container"
}

start_web() {
  docker compose up -d --no-deps --no-build --pull never web
}

rollback() {
  if ! set_context "$previous"; then
    status 'rollback failed: could not restore build state'
  elif [[ -z "$previous_image" ]]; then
    status 'no earlier local image'
  elif docker image tag "$retained_image" "$previous_image_name" &&
       { { (( ! switch_attempted )) && [[ "$(web_container_image)" == "$previous_image" ]]; } || start_web; } &&
       [[ "$(web_container_image)" == "$previous_image" ]]; then
    detail "Restored image $previous_image"
    status 'previous image restored'
  else
    status 'rollback failed: check the server log'
  fi
}

fail() {
  detail "$1"
  status "$1"
  rollback
  "$alert" 'Deploy failed' "$app failed at commit ${sha:0:12}. See $log." || true
  exit 1
}

if [[ "$kind" == django ]]; then
  status 'backing up before migration'
  if ! "$backup"; then
    "$alert" 'Deploy backup failed' "$app has not been redeployed. See $log." || true
    stop 'pre-deploy backup failed'
  fi
fi

retained_image="selfhost-kit-rollback/$app:previous"
previous_image_name=$(web_image_name) || stop 'could not determine the web image'
previous_container=$(docker compose ps --all --quiet web) || stop 'could not check the previous container'
[[ "$previous_container" != *[[:space:]]* ]] || stop 'deploy supports one web container'
previous_image=
if [[ -n "$previous_container" ]]; then
  previous_image=$(docker inspect --format '{{.Image}}' "$previous_container") ||
    stop 'could not identify the previous image'
  docker image tag "$previous_image" "$retained_image" || stop 'could not retain the previous image'
  detail "Retained $previous_image for the previous release"
else
  # A stopped or removed service may have been deliberately cleared. Use a
  # recorded image only when its tag is tied to the configured commit.
  if [[ -n "$previous" ]]; then
    pinned_image="selfhost-kit-release/$app:$previous_sha"
    if previous_image=$(docker image inspect --format '{{.Id}}' "$pinned_image" 2>/dev/null); then
      docker image tag "$previous_image" "$retained_image" || stop 'could not retain the previous image'
    else
      previous_image=
    fi
  fi
fi
switch_attempted=0

detail "Deploying $sha from $git_url, health check $url"
set_context "$prefix$sha" || stop 'could not update build state'
image_name=$(web_image_name) || fail 'could not determine the build image'
docker compose build web || fail 'build failed'
built_image=$(docker image inspect --format '{{.Id}}' "$image_name") || fail 'could not verify the build image'
if [[ "$kind" == django ]]; then
  status 'running migrations'
  docker compose run --rm --no-deps --pull never -T web python manage.py migrate --noinput </dev/null || fail 'migration failed'
fi
switch_attempted=1
start_web || fail 'container failed to start'

for (( attempt=1; attempt<=30; attempt++ )); do
  if code=$(curl -sS -H 'Cache-Control: no-cache' -o /dev/null -m 6 -w '%{http_code}' "$url") &&
     [[ "$code" == 200 && "$(web_container_image)" == "$built_image" ]]; then
    release_image="selfhost-kit-release/$app:$sha"
    docker image tag "$built_image" "$release_image" || fail 'could not retain the deployed image'
    if [[ -n "$previous" && "$previous_sha" != "$sha" ]]; then
      docker image rm "selfhost-kit-release/$app:$previous_sha" >/dev/null 2>&1 || true
    fi
    detail "Running revision $sha with image $built_image"
    status 'deployed'
    exit 0
  fi
  sleep 3
done
detail "Health check returned ${code:-no response} for $url"
fail 'health check failed'
