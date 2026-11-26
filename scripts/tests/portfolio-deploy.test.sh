#!/usr/bin/env bash
# Tests for deploy-app.sh using fake git, docker, curl, sleep, flock and selfhost-alert (nothing real is touched).
# Run: bash scripts/tests/portfolio-deploy.test.sh
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="$HERE/../deploy-app.sh"
SSH="$HERE/../deploy-app-ssh.sh"
pass=0; fail=0
(( EUID != 0 )) || { echo 'Run this suite as a regular user.' >&2; exit 1; }
root=$(mktemp -d)
trap 'rm -rf "$root"' EXIT
ok() { pass=$((pass+1)); echo "ok   - $1"; }
bad() { fail=$((fail+1)); echo "FAIL - $1"; }
check() { if eval "$2"; then ok "$1"; else bad "$1"; fi; }

SHA1=1111111111111111111111111111111111111111
SHA2=2222222222222222222222222222222222222222

setup() {
  W="$(mktemp -d "$root/case.XXXXXX")"; BIN="$W/bin"; mkdir -p "$BIN" "$W/srv/django-notes" "$W/srv/static-site" "$W/lock"
  : > "$W/calls"; : > "$W/alerts"
  cp "$HERE/../../templates/deploy/deploy-apps.conf" "$W/config"
  chmod 600 "$W/config"
  cat > "$BIN/git" <<'F'
#!/usr/bin/env bash
printf 'git %s\n' "$*" >> "$CALLS"
[[ "$1" == "ls-remote" ]] && { [[ -n "${FAKE_TIP:-}" ]] && printf '%s\trefs/heads/main\n' "$FAKE_TIP"; exit 0; }
exit 1
F
  cat > "$BIN/docker" <<'F'
#!/usr/bin/env bash
echo "docker $*" >> "$CALLS"
echo "NOISY-DOCKER-ERROR $*" >&2
old=sha256:$(printf '2%.0s' {1..64})
new=sha256:$(printf '1%.0s' {1..64})
case "$*" in
  'compose config --images web') echo selfhost-example-web ;;
  'compose ps --all --quiet web'|'compose ps --quiet web')
    [[ -z "${FAKE_NO_CONTAINER:-}" || -f "$CALLS.started" ]] || exit 0
    echo container
    ;;
  "inspect --format {{.Image}} container")
    if [[ -f "$CALLS.started" && ! -f "$CALLS.restored" && -z "${FAKE_WRONG_IMAGE:-}" ]]; then echo "$new"; else echo "$old"; fi
    ;;
  'image inspect --format {{.Id}} selfhost-example-web') echo "$new" ;;
  'image inspect --format {{.Id}} selfhost-kit-release/'*) exit 1 ;;
  'image tag selfhost-kit-rollback/'*) touch "$CALLS.restored" ;;
  'compose build web')
    echo "NOISY-DOCKER-OUTPUT $*"
    [[ -z "${FAKE_BUILD_FAIL:-}" ]] || exit 1
    ;;
  'compose run --rm --no-deps --pull never -T web'*) [[ -z "${FAKE_MIGRATE_FAIL:-}" ]] || exit 1 ;;
  'compose up -d --no-deps --no-build --pull never web') touch "$CALLS.started" ;;
esac
exit 0
F
  cat > "$BIN/curl" <<'F'
#!/usr/bin/env bash
[[ -z "${FAKE_CURL_ERR:-}" ]] || printf 'curl: failed for %s\n' "$*" >&2
printf '%s' "${FAKE_CODE:-200}"
F
  printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/flock"
  printf '#!/usr/bin/env bash\necho "$*" >> "$ALERTS"\n' > "$BIN/selfhost-alert"
  printf '#!/usr/bin/env bash\necho backup >> "$CALLS"\n[[ -n "${FAKE_BACKUP_FAIL:-}" ]] && exit 1\nexit 0\n' > "$W/backup"
  printf '#!/usr/bin/env bash\nexit 0\n' > "$BIN/sleep"
  chmod +x "$BIN"/* "$W/backup"
}
run() { # run <app> <sha>
  ( export PATH="$BIN:$PATH" CALLS="$W/calls" ALERTS="$W/alerts" SELFHOST_TEST_SRV="$W/srv" SELFHOST_TEST_LOG="$W/log" SELFHOST_TEST_LOCK="$W/lock" \
           SELFHOST_TEST_BACKUP="$W/backup" SELFHOST_TEST_CONFIG="$W/config" SELFHOST_TEST_ALERT="$BIN/selfhost-alert"; bash "$SCRIPT" "$@" ) >"$W/out" 2>&1
}

# 1. unknown app and bad commit ids are refused
setup; run evil "$SHA1"; check "unknown app refused (64)" '[[ $? -eq 64 ]]'
setup; run django-notes "not-a-sha"; rc=$?; check "bad commit id refused (64)" '[[ $rc -eq 64 ]]'
setup; run django-notes "${SHA1} extra"; rc=$?; check "commit id with extra text refused (64)" '[[ $rc -eq 64 ]]'

# 2. a commit that is not the tip of main is skipped, nothing is built
setup; FAKE_TIP=$SHA2 run django-notes "$SHA1"; rc=$?
check "older commit is skipped with success" '[[ $rc -eq 0 ]] && grep -q skipped "$W/out"'
check "older commit builds nothing" '! grep -q build "$W/calls"'

# 3. GitHub unreachable: refuse, change nothing
setup; FAKE_TIP="" run django-notes "$SHA1"; rc=$?
check "no tip means failure (69) and no build" '[[ $rc -eq 69 ]] && ! grep -q build "$W/calls"'

# 4. a good deploy of a database app: backup, build, migrate, up, ref recorded
setup; echo "APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2" > "$W/srv/django-notes/.env"; echo "OTHER=keep" >> "$W/srv/django-notes/.env"
FAKE_TIP=$SHA1 run django-notes "$SHA1"; rc=$?
check "good deploy succeeds" '[[ $rc -eq 0 ]]'
check "good deploy order: backup, build, migrate, up" 'a=$(grep -n "^backup" "$W/calls" | head -1 | cut -d: -f1); b=$(grep -n "^docker compose build web$" "$W/calls" | cut -d: -f1); c=$(grep -n "run --rm --no-deps --pull never -T web python manage.py migrate" "$W/calls" | cut -d: -f1); d=$(grep -n "up -d --no-deps --no-build --pull never web" "$W/calls" | cut -d: -f1); [[ $a -lt $b && $b -lt $c && $c -lt $d ]]'
check "good deploy writes the new commit and keeps other .env lines" 'grep -q "^APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA1\$" "$W/srv/django-notes/.env" && grep -q "^OTHER=keep\$" "$W/srv/django-notes/.env"'
check "good deploy sends no alert" '[[ ! -s "$W/alerts" ]]'

# 4b. nothing from docker reaches the caller (it is shown in the public GitHub Actions log); it is kept in the server log
check "docker output stays out of what the caller sees" '! grep -q NOISY-DOCKER "$W/out"'
check "docker output is kept in the server log" 'grep -q NOISY-DOCKER "$W/log"'
check "the caller still sees the status lines" 'grep -q "deploy: deployed" "$W/out"'

# 5. an app without a database skips backup and migration
setup; FAKE_TIP=$SHA1 run static-site "$SHA1"; rc=$?
check "static app deploys without backup or migration" '[[ $rc -eq 0 ]] && ! grep -q "^backup" "$W/calls" && ! grep -q migrate "$W/calls"'

# 6. failed backup: nothing changes, alert sent
setup; echo "APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2" > "$W/srv/django-notes/.env"; FAKE_TIP=$SHA1 FAKE_BACKUP_FAIL=1 run django-notes "$SHA1"; rc=$?
check "failed backup stops the deploy before any change" '[[ $rc -ne 0 ]] && ! grep -q build "$W/calls" && grep -q "^APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2\$" "$W/srv/django-notes/.env" && [[ -s "$W/alerts" ]]'

# 7. failed build: old commit restored, alert sent
setup; echo "APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2" > "$W/srv/django-notes/.env"; FAKE_TIP=$SHA1 FAKE_BUILD_FAIL=1 run django-notes "$SHA1"; rc=$?
check "failed build restores the previous commit and alerts" '[[ $rc -ne 0 ]] && grep -q "^APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2\$" "$W/srv/django-notes/.env" && [[ -s "$W/alerts" ]]'

# 8. failed migration: old commit restored, alert sent, app not restarted with the new image first
setup; echo "APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2" > "$W/srv/django-notes/.env"; FAKE_TIP=$SHA1 FAKE_MIGRATE_FAIL=1 run django-notes "$SHA1"; rc=$?
check "failed migration restores the previous commit and alerts" '[[ $rc -ne 0 ]] && grep -q "^APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2\$" "$W/srv/django-notes/.env" && [[ -s "$W/alerts" ]]'
check "failed migration never restarts the app on the new build first" '! (grep -n "up -d --no-deps --no-build --pull never web" "$W/calls" | head -1 | grep -q .) || [[ $(grep -c "up -d --no-deps --no-build --pull never web" "$W/calls") -le 1 ]]'

# 9. health check fails: rolled back and alerted
setup; echo "APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2" > "$W/srv/django-notes/.env"; FAKE_TIP=$SHA1 FAKE_CODE=502 run django-notes "$SHA1"; rc=$?
check "unhealthy site is rolled back and alerts" '[[ $rc -ne 0 ]] && grep -q "^APP_BUILD_CONTEXT=https://github.com/example/django-notes.git#$SHA2\$" "$W/srv/django-notes/.env" && [[ -s "$W/alerts" ]]'

# 10. the ssh wrapper accepts only a 40-character commit id and a plain app name
( unset SSH_ORIGINAL_COMMAND; bash "$SSH" django-notes ) >/dev/null 2>&1; check "ssh wrapper refuses no command" '[[ $? -eq 64 ]]'
( SSH_ORIGINAL_COMMAND="$SHA1 extra" bash "$SSH" django-notes ) >/dev/null 2>&1; check "ssh wrapper refuses extra text" '[[ $? -eq 64 ]]'
( SSH_ORIGINAL_COMMAND="$SHA1" bash "$SSH" "../etc" ) >/dev/null 2>&1; check "ssh wrapper refuses a bad app name" '[[ $? -eq 64 ]]'


# Configuration, public output and server state.
setup; FAKE_TIP=$SHA1 run static-site "$SHA1"; rc=$?
check "each app queries its configured repository" '[[ $rc -eq 0 ]] && grep -q "https://github.com/example/static-site.git" "$W/calls"'
check "deployed commit stays owner-only" '[[ "$(ls -l "$W/srv/static-site/.env" | cut -c1-10)" == "-rw-------" ]]'
check "success output omits URLs, local paths and tool output" '! grep -Eq "https?://|/srv/|NOISY|github\.com" "$W/out"'

setup; FAKE_TIP=$SHA1 FAKE_CODE=503 FAKE_CURL_ERR=1 run django-notes "$SHA1"; rc=$?
check "failure output omits URLs, local paths and tool output" '[[ $rc -ne 0 ]] && ! grep -Eq "https?://|/srv/|NOISY|github\.com" "$W/out"'
check "failure keeps curl diagnostics in the server log" 'grep -q "curl: failed for" "$W/log" && grep -q "notes.example.com" "$W/log"'
check "failed first deploy removes the attempted pin" '! grep -q "^APP_BUILD_CONTEXT=" "$W/srv/django-notes/.env"'

setup; printf 'static-site|example/extra|https://extra.example.com/|static\n' >> "$W/config"
FAKE_TIP=$SHA1 run static-site "$SHA1"; rc=$?
check "duplicate app entries fail before reaching Git" '[[ $rc -ne 0 && ! -s "$W/calls" ]]'

setup
cat > "$BIN/sudo" <<'F'
#!/usr/bin/env bash
printf '%s\n' "$@" > "$CALLS"
F
chmod +x "$BIN/sudo"
PATH="$BIN:$PATH" CALLS="$W/calls" SSH_ORIGINAL_COMMAND="$SHA1" bash "$SSH" static-site
check "the forced command sends only the fixed app and commit to sudo" '[[ "$(cat "$W/calls")" == "$(printf "%s\n" -n /usr/local/sbin/deploy-app static-site "$SHA1")" ]]'

# Rollback uses the running image, and HTTP 200 alone is insufficient.
setup; echo "APP_BUILD_CONTEXT=https://github.com/example/static-site.git#$SHA2" > "$W/srv/static-site/.env"
FAKE_TIP=$SHA1 FAKE_CODE=503 run static-site "$SHA1"; rc=$?
check "rollback restores the retained image with one build and no pulls" '[[ $rc -ne 0 ]] && [[ $(grep -c "^docker compose build web$" "$W/calls") == 1 ]] && [[ $(grep -c "up -d --no-deps --no-build --pull never web" "$W/calls") == 2 ]] && grep -q "image tag selfhost-kit-rollback/static-site:previous selfhost-example-web" "$W/calls" && grep -q "previous image restored" "$W/out"'

setup; FAKE_TIP=$SHA1 FAKE_WRONG_IMAGE=1 run static-site "$SHA1"; rc=$?
check "an HTTP 200 from a different running image fails verification" '[[ $rc -ne 0 ]] && ! grep -q "deploy: deployed" "$W/out"'

setup; FAKE_TIP=$SHA1 FAKE_CODE=503 FAKE_NO_CONTAINER=1 run static-site "$SHA1"; rc=$?
check "a first deploy with no older image reports that fact" '[[ $rc -ne 0 ]] && grep -q "no earlier local image" "$W/out" && ! grep -q "previous image restored" "$W/out"'

setup; FAKE_TIP=$SHA1 run static-site "$SHA1"; rc=$?
check "success records the running image and pins it locally" '[[ $rc -eq 0 ]] && grep -q "Running revision" "$W/log" && grep -q "selfhost-kit-release/static-site:$SHA1" "$W/calls"'

echo; echo "$pass passed, $fail failed"; [[ $fail -eq 0 ]]
