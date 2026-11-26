#!/usr/bin/env bash
# The unit runs in the directory for one runner project.
set -euo pipefail
if ! docker compose exec -T agent pgrep -x Runner.Listener >/dev/null 2>&1; then
  echo 'runner unavailable: skipped'
  exit 0
fi
if docker compose exec -T agent pgrep -x Runner.Worker >/dev/null 2>&1; then
  echo 'runner busy: skipped'
  exit 0
fi
docker compose exec -T engine docker -H unix:///run/kit-engine/docker.sock builder prune -f --filter until=96h
echo 'old builder cache pruned'
