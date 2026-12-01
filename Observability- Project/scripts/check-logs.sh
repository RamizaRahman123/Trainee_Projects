#!/usr/bin/env bash
# Show the same Kubernetes workload logs via `microk8s kubectl logs` and via Loki (LogQL),
# proving the logs in Grafana originate from the live cluster.
source "$(dirname "$0")/lib.sh"

hdr "microk8s kubectl get pods -n order-workload / monitoring"
$KUBECTL get pods -n order-workload -o wide
$KUBECTL get pods -n monitoring -o wide

POD=$($KUBECTL get pods -n order-workload -l app=order-worker -o jsonpath='{.items[0].metadata.name}')

hdr "microk8s kubectl logs $POD (last 8 lines, stdout+stderr)"
$KUBECTL logs -n order-workload "$POD" --tail=8

hdr "microk8s kubectl logs $POD — errors/warnings only (last 5)"
$KUBECTL logs -n order-workload "$POD" --tail=500 | grep -E 'level=(ERROR|WARNING)' | tail -5 || true

hdr "Alloy health"
$KUBECTL get ds alloy -n monitoring
ALLOY=$($KUBECTL get pods -n monitoring -l app.kubernetes.io/name=alloy -o jsonpath='{.items[0].metadata.name}')
$KUBECTL exec -n monitoring "$ALLOY" -c alloy -- wget -qO- http://localhost:12345/-/ready 2>/dev/null || true
echo
echo "  errors in Alloy log (last 10 min): $($KUBECTL logs -n monitoring "$ALLOY" -c alloy --since=10m | grep -c 'level=error' || true)"

lq() { # lq <LogQL> <limit>
  curl -fsS -G "$LOKI_URL/loki/api/v1/query_range" --data-urlencode "query=$1" \
    --data-urlencode "limit=$2" --data-urlencode "since=15m" --data-urlencode "direction=backward" |
    python3 -c '
import json, sys, datetime
rows = []
for s in json.load(sys.stdin)["data"]["result"]:
    lbl = s["stream"]
    for ts, line in s["values"]:
        rows.append((int(ts), lbl.get("pod","?"), lbl.get("stream","?"), line))
for ts, pod, stream, line in sorted(rows, reverse=True)[:int(sys.argv[1])]:
    t = datetime.datetime.fromtimestamp(ts/1e9, datetime.UTC).strftime("%H:%M:%S.%f")[:-3]
    print(f"  {t}  {pod}  [{stream}]  {line[:170]}")' "$2"
}

hdr "Loki ingestion: labels and namespaces"
curl -fsS "$LOKI_URL/loki/api/v1/labels"; echo
curl -fsS "$LOKI_URL/loki/api/v1/label/namespace/values"; echo

hdr "LogQL: {namespace=\"order-workload\", pod=\"$POD\"}  (latest 8)"
lq "{namespace=\"order-workload\", pod=\"$POD\"}" 8

hdr "LogQL: {namespace=\"order-workload\", stream=\"stderr\"} |= \"level=ERROR\"  (latest 5)"
lq '{namespace="order-workload", stream="stderr"} |= "level=ERROR"' 5

hdr "LogQL metric: errors per pod in the last 15m"
curl -fsS -G "$LOKI_URL/loki/api/v1/query" \
  --data-urlencode 'query=sum by (pod) (count_over_time({namespace="order-workload"} |= "level=ERROR" [15m]))' |
  python3 -c 'import json,sys;[print("  ",r["metric"],r["value"][1]) for r in json.load(sys.stdin)["data"]["result"]]'
