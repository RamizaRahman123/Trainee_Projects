#!/usr/bin/env bash
# Switch Grafana alert e-mails from the local Mailpit inbox to a real Gmail account.
#
#   scripts/configure-gmail.sh [gmail-address]   prompt for the App Password (hidden), update .env,
#                                                recreate Grafana, send a test e-mail
#   scripts/configure-gmail.sh --test            only send a test e-mail with the current settings
#   scripts/configure-gmail.sh --mailpit         switch back to the local Mailpit test inbox
#
# The App Password is written only to .env (git-ignored, chmod 600). It is never echoed,
# never passed on a command line and never written to any tracked file.
# Create one at https://myaccount.google.com/apppasswords (2-Step Verification must be on).
source "$(dirname "$0")/lib.sh"

set_env() { # set_env KEY VALUE  (value read from the environment, safe for any characters)
  KEY="$1" VAL="$2" python3 - <<'PY'
import os, pathlib, re
p = pathlib.Path(".env"); key, val = os.environ["KEY"], os.environ["VAL"]
lines = p.read_text().splitlines()
for i, l in enumerate(lines):
    if re.match(rf"^{re.escape(key)}=", l):
        lines[i] = f"{key}={val}"; break
else:
    lines.append(f"{key}={val}")
p.write_text("\n".join(lines) + "\n")
PY
}

recreate_grafana() {
  hdr "Recreating Grafana with the new SMTP settings"
  $COMPOSE up -d grafana
  for _ in $(seq 40); do
    curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/health" >/dev/null 2>&1 && break
    sleep 3
  done
  sleep 5
}

send_test() {
  set -a; . ./.env; set +a
  local to="${ALERT_EMAIL_TO:?ALERT_EMAIL_TO missing in .env}"
  hdr "Sending a test e-mail through Grafana ($(grep -E '^SMTP_HOST=' .env | cut -d= -f2))"
  TO="$to" python3 - <<'PY' >"${TMPDIR:-/tmp}/gf-test-body.json"
import json, os
print(json.dumps({"receivers": [{"name": "email-oncall", "grafana_managed_receiver_configs": [
    {"uid": "", "name": "email-oncall", "type": "email", "disableResolveMessage": False,
     "settings": {"addresses": os.environ["TO"], "singleEmail": True}, "secureSettings": {}}]}]}))
PY
  curl -sS -u "$GF_ADMIN_USER:$GF_ADMIN_PASSWORD" -H 'Content-Type: application/json' \
    -X POST "$GRAFANA_URL/api/alertmanager/grafana/config/api/v1/receivers/test" \
    --data @"${TMPDIR:-/tmp}/gf-test-body.json" | python3 -c '
import json, sys
raw = sys.stdin.read()
try:
    d = json.loads(raw)
except ValueError:
    print("  unexpected response:", raw[:300]); sys.exit(1)
ok = True
for r in d.get("receivers", []):
    for c in r.get("grafana_managed_receiver_configs", []):
        status = c.get("status"); err = c.get("error", "")
        print("  receiver %s: %s %s" % (r.get("name"), status, err))
        ok = ok and status == "ok"
if not d.get("receivers"):
    print("  response:", raw[:300]); ok = False
sys.exit(0 if ok else 1)' &&
    echo "  OK: test e-mail sent. Check the inbox (and Spam) of the configured recipient." ||
    { echo "  FAILED: see the error above (wrong App Password, 2-Step Verification off, or network)." >&2; return 1; }
  rm -f "${TMPDIR:-/tmp}/gf-test-body.json"
}

case "${1:-}" in
  --test) send_test; exit ;;
  --mailpit)
    set_env SMTP_HOST mailpit:1025; set_env SMTP_USER ""; set_env SMTP_PASSWORD ""
    set_env SMTP_FROM_ADDRESS grafana-alerts@observability.local
    set_env SMTP_STARTTLS_POLICY OpportunisticStartTLS
    set_env ALERT_EMAIL_TO oncall@observability.local
    recreate_grafana; send_test; exit ;;
esac

EMAIL="${1:-}"
[[ -n "$EMAIL" ]] || read -rp "Gmail address: " EMAIL
[[ "$EMAIL" =~ ^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$ ]] || { echo "invalid e-mail address" >&2; exit 1; }

echo "Create an App Password at https://myaccount.google.com/apppasswords"
read -rsp "Paste the 16-character Gmail App Password (input hidden): " APP_PW; echo
APP_PW="${APP_PW//[[:space:]]/}" # Google shows it in groups of 4 separated by spaces
[[ ${#APP_PW} -eq 16 ]] || { echo "expected 16 characters, got ${#APP_PW}" >&2; exit 1; }

cp -p .env .env.bak && chmod 600 .env.bak
set_env SMTP_ENABLED true
set_env SMTP_HOST smtp.gmail.com:587
set_env SMTP_USER "$EMAIL"
set_env SMTP_PASSWORD "$APP_PW"
set_env SMTP_FROM_ADDRESS "$EMAIL"
set_env SMTP_FROM_NAME '"Grafana Alerts"'
set_env SMTP_STARTTLS_POLICY MandatoryStartTLS
set_env SMTP_SKIP_VERIFY false
set_env ALERT_EMAIL_TO "$EMAIL"
chmod 600 .env
unset APP_PW
echo "Updated .env (previous version saved as .env.bak)."

recreate_grafana
send_test
