#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
docker build --check .
grep -q '<h1>Selfhost Kit static example</h1>' index.html
