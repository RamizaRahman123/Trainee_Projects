#!/usr/bin/env bash
# Export every dashboard from the running Grafana into grafana/exported-dashboards/ (outside the provisioned folder).
# (The provisioned source-of-truth JSON lives in grafana/dashboards/.)
source "$(dirname "$0")/lib.sh"
OUT=grafana/exported-dashboards
mkdir -p "$OUT"
for uid in $(curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/search?type=dash-db" | python3 -c 'import json,sys;print(" ".join(d["uid"] for d in json.load(sys.stdin)))'); do
  curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/dashboards/uid/$uid" |
    python3 -c 'import json,sys; d=json.load(sys.stdin)["dashboard"]; d.pop("id",None); print(json.dumps(d,indent=2))' >"$OUT/$uid.json"
  echo "exported $OUT/$uid.json"
done
