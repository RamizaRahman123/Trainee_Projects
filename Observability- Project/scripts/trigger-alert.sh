#!/usr/bin/env bash
# Safely trigger an alert and verify the e-mail reaches the test inbox.
#
#   scripts/trigger-alert.sh target-down   stop the Order API until OrderApiTargetDown fires,
#                                           wait for the e-mail, then start it again (default)
#   scripts/trigger-alert.sh error-rate    send ~3 min of mixed traffic with >5% HTTP 500s
#                                           until OrderApiHighErrorRate fires
#   scripts/trigger-alert.sh wrong-api     call a wrong API path (/api/order -> 404) until
#                                           OrderApiWrongEndpoint fires, then use the correct
#                                           API (/api/orders) until it resolves
#
# With the default Mailpit inbox the e-mails are verified through the Mailpit API.
# With a real SMTP provider (e.g. Gmail) only the rule state is checked; look in your inbox.
source "$(dirname "$0")/lib.sh"

SCENARIO="${1:-target-down}"
TIMEOUT="${TIMEOUT:-420}"

rule_state() { # rule_state <title>
  curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/prometheus/grafana/api/v1/rules" | python3 -c '
import json, sys
for g in json.load(sys.stdin)["data"]["groups"]:
    for r in g["rules"]:
        if r["name"] == sys.argv[1]:
            print(r["state"]); break' "$1"
}

if [[ "${SMTP_HOST:-mailpit:1025}" == mailpit* ]]; then USE_MAILPIT=1; else USE_MAILPIT=0; fi

mail_count() {
  ((USE_MAILPIT)) || { echo "-"; return; }
  curl -fsS "$MAILPIT_URL/api/v1/search?query=$(python3 -c 'import urllib.parse,sys;print(urllib.parse.quote(sys.argv[1]))' "subject:\"$1\"")" |
    python3 -c 'import json,sys; print(json.load(sys.stdin)["messages_count"])' 2>/dev/null || echo 0
}

wait_for() { # wait_for <rule> <state> <mail-subject-fragment>
  local rule="$1" want="$2" subj="$3" start=$SECONDS before
  before=$(mail_count "$subj")
  if ((USE_MAILPIT)); then
    echo "  waiting up to ${TIMEOUT}s for rule '$rule' -> $want and a new e-mail (\"$subj\")"
  else
    echo "  waiting up to ${TIMEOUT}s for rule '$rule' -> $want (e-mail goes to ${ALERT_EMAIL_TO:-?} via ${SMTP_HOST}; check that inbox)"
  fi
  while ((SECONDS - start < TIMEOUT)); do
    st=$(rule_state "$rule"); now=$(mail_count "$subj")
    printf '  t+%3ds  rule=%-9s  mails(%s)=%s\n' $((SECONDS - start)) "$st" "$subj" "$now"
    if ((USE_MAILPIT)); then
      [[ "$st" == "$want" && "$now" -gt "$before" ]] && return 0
    elif [[ "$st" == "$want" ]]; then
      echo "  rule is $want: Grafana sends the e-mail within ~10-40 s"; sleep 40; return 0
    fi
    sleep 15
  done
  echo "  timed out" >&2; return 1
}

show_latest_mail() {
  ((USE_MAILPIT)) || { hdr "E-mail sent to ${ALERT_EMAIL_TO:-?} via ${SMTP_HOST}: check that inbox"; return; }
  hdr "Latest e-mail in test inbox ($MAILPIT_URL)"
  curl -fsS "$MAILPIT_URL/api/v1/messages?limit=1" | python3 -c '
import json, sys
m = json.load(sys.stdin)["messages"][0]
print("  Date   :", m["Created"]); print("  From   :", m["From"]["Address"])
print("  To     :", ", ".join(t["Address"] for t in m["To"])); print("  Subject:", m["Subject"])
print("  Snippet:", m["Snippet"][:300])'
}

case "$SCENARIO" in
  target-down)
    hdr "Stopping order-api to simulate an outage ($(date -u +%FT%TZ))"
    $COMPOSE stop order-api
    trap '$COMPOSE start order-api >/dev/null' EXIT
    wait_for OrderApiTargetDown firing "FIRING] OrderApiTargetDown" || true
    show_latest_mail
    hdr "Recovering: starting order-api ($(date -u +%FT%TZ))"
    $COMPOSE start order-api; trap - EXIT
    wait_for OrderApiTargetDown inactive "RESOLVED] OrderApiTargetDown" || true
    show_latest_mail
    ;;
  error-rate)
    hdr "Sending traffic with ~30% simulated failures ($(date -u +%FT%TZ))"
    end=$((SECONDS + 240))
    (while ((SECONDS < end)); do
      for _ in 1 2; do curl -s -o /dev/null -X POST "$APP_URL/api/orders" -H 'Content-Type: application/json' -d '{"item":"x","quantity":1}'; done
      curl -s -o /dev/null -X POST "$APP_URL/api/orders?fail=true" -H 'Content-Type: application/json' -d '{"item":"x","quantity":1}'
      sleep 0.3
    done) &
    loadpid=$!
    trap 'kill $loadpid 2>/dev/null || true' EXIT
    wait_for OrderApiHighErrorRate firing "FIRING] OrderApiHighErrorRate" || true
    kill $loadpid 2>/dev/null || true; trap - EXIT
    show_latest_mail
    ;;
  wrong-api)
    hdr "WRONG API: POST $APP_URL/api/order (typo, should be /api/orders) every 2s ($(date -u +%FT%TZ))"
    (while true; do
      code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$APP_URL/api/order" -H 'Content-Type: application/json' -d '{"item":"book","quantity":1}')
      echo "    POST /api/order -> $code"; sleep 2
    done) &
    loadpid=$!
    trap 'kill $loadpid 2>/dev/null || true' EXIT
    wait_for OrderApiWrongEndpoint firing "FIRING] OrderApiWrongEndpoint" || true
    kill $loadpid 2>/dev/null || true; trap - EXIT
    show_latest_mail
    hdr "CORRECTED API: POST $APP_URL/api/orders every 2s ($(date -u +%FT%TZ))"
    (while true; do
      code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$APP_URL/api/orders" -H 'Content-Type: application/json' -d '{"item":"book","quantity":1}')
      echo "    POST /api/orders -> $code"; sleep 2
    done) &
    loadpid=$!
    trap 'kill $loadpid 2>/dev/null || true' EXIT
    wait_for OrderApiWrongEndpoint inactive "RESOLVED] OrderApiWrongEndpoint" || true
    kill $loadpid 2>/dev/null || true; trap - EXIT
    show_latest_mail
    ;;
  *) echo "unknown scenario: $SCENARIO" >&2; exit 2 ;;
esac

hdr "Alert state history (Grafana annotations)"
curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/annotations?type=alert&limit=10" | python3 -c '
import json, sys, datetime
for a in reversed(json.load(sys.stdin)):
    t = datetime.datetime.fromtimestamp(a["time"]/1000, datetime.UTC).strftime("%F %TZ")
    print("  %s  %-24s %10s -> %s" % (t, a.get("alertName"), a.get("prevState") or "", a.get("newState")))'
