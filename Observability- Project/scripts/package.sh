#!/usr/bin/env bash
# Build the submission archive: scripts/package.sh <candidate-id>
# Produces ../<candidate-id>_observability.zip, excluding .env and other ignored files.
source "$(dirname "$0")/lib.sh"
ID="${1:?usage: scripts/package.sh <candidate-id>}"
NAME="${ID}_observability"
OUT="$(dirname "$ROOT_DIR")/${NAME}.zip"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/$NAME"
tar --exclude='.env' --exclude='*.zip' --exclude='__pycache__' --exclude='.pytest_cache' \
    --exclude='.git' --exclude='secrets' -cf - . | tar -xf - -C "$TMP/$NAME"
# Refuse to package if any real secret value from .env appears in the archive contents.
for secret in "${GF_ADMIN_PASSWORD:-}" "${SMTP_PASSWORD:-}" "${SMTP_USER:-}"; do
  [[ ${#secret} -ge 4 ]] || continue
  if grep -rIlF -- "$secret" "$TMP/$NAME"; then
    echo "refusing to package: a secret from .env was found in the files above" >&2; exit 1
  fi
done
rm -f "$OUT"
# python3's zipfile avoids depending on the zip package
(cd "$TMP" && python3 -m zipfile -c "$OUT" "$NAME")
python3 -c 'import sys,zipfile; z=zipfile.ZipFile(sys.argv[1]); print("created", sys.argv[1], "-", len(z.namelist()), "entries")' "$OUT"
