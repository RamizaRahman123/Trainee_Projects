#!/usr/bin/env bash
# Capture evidence screenshots with headless Chromium in the official Playwright container.
source "$(dirname "$0")/lib.sh"
IMAGE="mcr.microsoft.com/playwright/python:v1.49.0-noble"
# Credentials go through a private temp env-file (sudo drops the caller's environment,
# and -e VAR=value would expose the password in the process list).
ENVF="$(mktemp)"; chmod 600 "$ENVF"; trap 'rm -f "$ENVF"' EXIT
printf 'GF_ADMIN_USER=%s\nGF_ADMIN_PASSWORD=%s\n' "${GF_ADMIN_USER:-admin}" "$GF_ADMIN_PASSWORD" >"$ENVF"
$DOCKER run --rm --network host --ipc host --env-file "$ENVF" \
  -v "$ROOT_DIR/scripts:/work/scripts:ro" -v "$ROOT_DIR/evidence:/work/evidence" -w /work \
  --user "$(id -u):$(id -g)" -e HOME=/tmp \
  "$IMAGE" bash -c "pip install -q --user playwright==1.49.0 2>/dev/null; python3 scripts/screenshots.py evidence"
