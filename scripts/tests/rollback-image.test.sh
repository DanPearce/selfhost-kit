#!/usr/bin/env bash
# Uses Docker for the containers and images. Git and the external health check are stubs.
set -euo pipefail
(( EUID != 0 )) || { echo 'Run this test as a regular user.' >&2; exit 1; }
umask 077
root=$(cd "$(dirname "$0")/../.." && pwd)
work=$(mktemp -d)
app="rollback-test-$(openssl rand -hex 5)"
project="kit-$app"
dir="$work/srv/$app"
export COMPOSE_PROJECT_NAME="$project"
export TEST_REAL_DOCKER=$(command -v docker)
export TEST_BUILD_MARKER="$work/built"
export TEST_NEW_REVISION=$(openssl rand -hex 20)
previous=$(openssl rand -hex 20)

cleanup() {
  if [[ -f "$dir/compose.yaml" ]]; then
    "$TEST_REAL_DOCKER" compose -f "$dir/compose.yaml" down --volumes --rmi local >/dev/null 2>&1 || true
  fi
  "$TEST_REAL_DOCKER" image rm "selfhost-kit-rollback/$app:previous" >/dev/null 2>&1 || true
  rm -rf -- "$work"
}
trap cleanup EXIT

mkdir -p "$dir" "$work/bin" "$work/lock"
cp "$root/examples/static-site/"{.dockerignore,Dockerfile,Caddyfile} "$dir/"
cat > "$dir/compose.yaml" <<'YAML'
services:
  web:
    build: .
    ports: ["127.0.0.1::8080"]
YAML
printf '%s\n' 'Previous release' > "$dir/index.html"
printf 'APP_BUILD_CONTEXT=https://github.com/example/demo.git#%s\n' "$previous" > "$dir/.env"
printf '%s|example/demo|https://rollout.example.com/|static\n' "$app" > "$work/config"

cd "$dir"
docker compose up -d --build web
old_container=$(docker compose ps --quiet web)
old_image=$(docker inspect --format '{{.Image}}' "$old_container")
printf '%s\n' 'Replacement release' > index.html

cat > "$work/bin/docker" <<'SH'
#!/usr/bin/env bash
set -euo pipefail
case "$*" in
  'compose build web')
    [[ ! -f "$TEST_BUILD_MARKER" ]] || { echo 'Second build unavailable.' >&2; exit 70; }
    touch "$TEST_BUILD_MARKER"
    ;;
  *pull*)
    [[ "$*" == 'compose up -d --no-deps --no-build --pull never web' ]] || exit 70
    ;;
esac
exec "$TEST_REAL_DOCKER" "$@"
SH
cat > "$work/bin/git" <<'SH'
#!/usr/bin/env bash
printf '%s\trefs/heads/main\n' "$TEST_NEW_REVISION"
SH
printf '#!/usr/bin/env bash\nprintf "503"\n' > "$work/bin/curl"
printf '#!/usr/bin/env bash\nexit 0\n' > "$work/bin/flock"
cp "$work/bin/flock" "$work/bin/sleep"
chmod 700 "$work/bin/"*

if PATH="$work/bin:$PATH" SELFHOST_TEST_CONFIG="$work/config" SELFHOST_TEST_SRV="$work/srv" \
    SELFHOST_TEST_LOG="$work/deploy.log" SELFHOST_TEST_LOCK="$work/lock" \
    SELFHOST_TEST_BACKUP=/dev/null SELFHOST_TEST_ALERT=/usr/bin/true \
    bash "$root/scripts/deploy-app.sh" "$app" "$TEST_NEW_REVISION" >"$work/output" 2>&1; then
  echo 'Expected the unhealthy revision to fail.' >&2
  exit 1
fi
grep -Fxq 'deploy: health check failed' "$work/output"
grep -Fxq 'deploy: previous image restored' "$work/output" || { cat "$work/output"; tail -20 "$work/deploy.log"; exit 1; }
restored=$(docker compose ps --quiet web)
[[ "$restored" != "$old_container" ]]
[[ "$(docker inspect --format '{{.Image}}' "$restored")" == "$old_image" ]]
[[ "$(cat .env)" == "APP_BUILD_CONTEXT=https://github.com/example/demo.git#$previous" ]]
address=$(docker compose port web 8080)
[[ "$address" =~ ^127[.]0[.]0[.]1:[0-9]+$ ]]
[[ "$(curl -fsS --retry 5 --retry-connrefused --retry-delay 1 "http://$address/")" == 'Previous release' ]]
echo 'Cached rollback passed. A new container is serving the original image.'
