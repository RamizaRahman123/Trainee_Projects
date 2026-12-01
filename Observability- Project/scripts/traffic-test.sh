#!/usr/bin/env bash
# Generate traffic against the Order API and show before/after metric values.
#
#   scripts/traffic-test.sh normal  [N]        N normal orders, ~2 req/s       (default 20)
#   scripts/traffic-test.sh burst   [SECONDS]  high rate, ~25+ req/s            (default 60)
#   scripts/traffic-test.sh failure [N]        N controlled HTTP 500 failures   (default 30)
#   scripts/traffic-test.sh invalid [N]        N invalid payloads -> HTTP 400   (default 10)
#   scripts/traffic-test.sh slow    [N]        N orders with +400 ms latency    (default 20)
#   scripts/traffic-test.sh all                normal + burst 30s + failure + slow
source "$(dirname "$0")/lib.sh"

MODE="${1:-all}"
ARG="${2:-}"

snapshot() {
  local m="$1"
  echo "  http_requests_total (POST /api/orders):"
  curl -fsS "$APP_URL/metrics" | grep -E '^http_requests_total\{.*endpoint="/api/orders"' | sed 's/^/    /' || true
  echo "  business counters:"
  curl -fsS "$APP_URL/metrics" | grep -E '^orders_(created|failed)_total\{' | sed 's/^/    /' || true
  echo "  latency histogram (POST /api/orders) — selected buckets:"
  curl -fsS "$APP_URL/metrics" |
    grep -E '^http_request_duration_seconds_(bucket\{.*endpoint="/api/orders".*le="(0.05|0.1|0.5|1.0|\+Inf)"|count\{.*endpoint="/api/orders")' |
    sed 's/^/    /' || true
  [[ "$m" == "after" ]] || return 0
}

order_json() {
  local cats=(books electronics grocery clothing) c=${RANDOM}
  printf '{"item":"item-%d","category":"%s","quantity":%d,"price":%d.%02d}' \
    "$c" "${cats[c % 4]}" $((c % 5 + 1)) $((c % 90 + 5)) $((c % 100))
}

post() { # post <extra curl args...>  -> prints status code
  curl -s -o /dev/null -w '%{http_code}\n' -X POST "$APP_URL/api/orders" \
    -H 'Content-Type: application/json' "$@"
}

run_normal() {
  local n="${1:-20}"
  hdr "Normal traffic: $n orders at ~2 req/s"
  for _ in $(seq "$n"); do post -d "$(order_json)"; sleep 0.5; done | sort | uniq -c
}

run_burst() {
  local secs="${1:-60}" end=$((SECONDS + ${1:-60}))
  hdr "Burst traffic: 8 parallel clients for ${secs}s"
  for w in $(seq 8); do
    (while ((SECONDS < end)); do post -d "$(order_json)"; curl -s -o /dev/null "$APP_URL/health"; done) &
  done | sort | uniq -c
  wait
}

run_failure() {
  local n="${1:-30}"
  hdr "Controlled failure: $n requests with X-Simulate-Failure: true (expect HTTP 500)"
  for _ in $(seq "$n"); do post -H 'X-Simulate-Failure: true' -d "$(order_json)"; sleep 0.2; done | sort | uniq -c
}

run_invalid() {
  local n="${1:-10}"
  hdr "Invalid payloads: $n requests (expect HTTP 400)"
  for _ in $(seq "$n"); do post -d '{"item":"","quantity":0}'; done | sort | uniq -c
}

run_slow() {
  local n="${1:-20}"
  hdr "Slow requests: $n orders with +400 ms artificial latency"
  for _ in $(seq "$n"); do post -H 'X-Simulate-Delay-Ms: 400' -d "$(order_json)"; done | sort | uniq -c
}

hdr "Sample responses"
echo "GET  /health                  -> $(curl -s -w ' [%{http_code}]' "$APP_URL/health")"
echo "POST /api/orders (valid)      -> $(curl -s -w ' [%{http_code}]' -X POST "$APP_URL/api/orders" -H 'Content-Type: application/json' -d '{"item":"demo-book","category":"books","quantity":1,"price":12.5}')"
echo "POST /api/orders (invalid)    -> $(curl -s -w ' [%{http_code}]' -X POST "$APP_URL/api/orders" -H 'Content-Type: application/json' -d '{"item":"","quantity":0}')"
echo "POST /api/orders (failure)    -> $(curl -s -w ' [%{http_code}]' -X POST "$APP_URL/api/orders?fail=true" -H 'Content-Type: application/json' -d '{"item":"x","quantity":1}')"

hdr "BEFORE"
snapshot before

case "$MODE" in
  normal) run_normal "${ARG:-20}" ;;
  burst) run_burst "${ARG:-60}" ;;
  failure) run_failure "${ARG:-30}" ;;
  invalid) run_invalid "${ARG:-10}" ;;
  slow) run_slow "${ARG:-20}" ;;
  all) run_normal 20; run_burst 30; run_failure 30; run_invalid 10; run_slow 20 ;;
  *) echo "unknown mode: $MODE" >&2; exit 2 ;;
esac

hdr "AFTER"
snapshot after
echo
echo "Prometheus scrapes every 15s; dashboard rates update within ~30-60s."
