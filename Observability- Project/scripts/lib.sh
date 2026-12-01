# shellcheck shell=bash
# Shared helpers for the scripts in this directory. Source, don't execute.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

# Use sudo only when the current user is not in the docker / microk8s groups.
if docker info >/dev/null 2>&1; then DOCKER="docker"; else DOCKER="sudo docker"; fi
if microk8s status >/dev/null 2>&1; then MK8S="microk8s"; else MK8S="sudo microk8s"; fi
KUBECTL="$MK8S kubectl"
HELM="$MK8S helm3"
COMPOSE="$DOCKER compose"

APP_URL="${APP_URL:-http://127.0.0.1:8000}"
PROM_URL="${PROM_URL:-http://127.0.0.1:9090}"
GRAFANA_URL="${GRAFANA_URL:-http://127.0.0.1:3000}"
LOKI_URL="${LOKI_URL:-http://127.0.0.1:3100}"
MAILPIT_URL="${MAILPIT_URL:-http://127.0.0.1:8025}"

if [[ -f .env ]]; then set -a; . ./.env; set +a; fi
GF_AUTH="${GF_ADMIN_USER:-admin}:${GF_ADMIN_PASSWORD:-}"

hdr() { # colored only on a terminal, so tee'd evidence files stay clean
  if [[ -t 1 ]]; then printf '\n\033[1;36m== %s ==\033[0m\n' "$*"; else printf '\n== %s ==\n' "$*"; fi
}

# promq '<PromQL>'  -> prints "labels value" lines from an instant query
promq() {
  curl -fsS -G "$PROM_URL/api/v1/query" --data-urlencode "query=$1" | python3 -c '
import json, sys
for r in json.load(sys.stdin)["data"]["result"]:
    m = {k: v for k, v in r["metric"].items() if k != "__name__"}
    print(m or "{}", r["value"][1])'
}

# metric_value '<PromQL>' -> first scalar value (or 0)
metric_value() {
  curl -fsS -G "$PROM_URL/api/v1/query" --data-urlencode "query=$1" | python3 -c '
import json, sys
r = json.load(sys.stdin)["data"]["result"]
print(r[0]["value"][1] if r else "0")'
}
