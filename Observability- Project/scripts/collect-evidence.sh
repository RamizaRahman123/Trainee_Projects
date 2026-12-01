#!/usr/bin/env bash
# Capture text evidence from the live system into evidence/*.txt.
# Secrets are never printed (docker compose config output is redacted).
source "$(dirname "$0")/lib.sh"
mkdir -p evidence
redact() { sed -E 's/((PASSWORD|_USER|ADDRESSES|ALERT_EMAIL_TO)[^:=]*[:=] *)"?[^" ]+"?/\1"***"/I'; }

{
  hdr "Date"; date -u +%FT%TZ
  hdr "Ubuntu version"; lsb_release -a 2>/dev/null || cat /etc/os-release; uname -r
  hdr "Tool versions"
  $DOCKER --version; $COMPOSE version
  $MK8S version; $KUBECTL version 2>/dev/null; $HELM version --short
  hdr "microk8s status --wait-ready"; $MK8S status --wait-ready
  hdr "microk8s kubectl get nodes -o wide"; $KUBECTL get nodes -o wide
  hdr "microk8s kubectl get pods -A"; $KUBECTL get pods -A -o wide
  hdr "docker compose ps"; $COMPOSE ps
  hdr "Listening sockets (no observability port on 0.0.0.0)"
  sudo ss -ltnp | grep -E ':(3000|3100|8000|8025|9090|9100)\b'
  hdr "docker volumes"; $DOCKER volume ls --filter name=observability
  hdr "Directory structure"
  find . -path ./.git -prune -o -path '*/__pycache__' -prune -o -name '.env' -prune -o -print | sort | sed 's|^\./||'
} 2>&1 | tee evidence/01-environment.txt

$COMPOSE config 2>/dev/null | redact >evidence/02-docker-compose-config.txt
echo "wrote evidence/02-docker-compose-config.txt (credentials redacted)"

scripts/promql-checks.sh 2>&1 | tee evidence/04-promql-and-crosschecks.txt
scripts/check-logs.sh 2>&1 | tee evidence/05-kubernetes-logs.txt

{
  hdr "Grafana data sources"
  curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/datasources" | python3 -c 'import json,sys;[print("  %-11s uid=%-11s type=%-11s url=%s" % (d["name"], d["uid"], d["type"], d["url"])) for d in json.load(sys.stdin)]'
  hdr "Grafana dashboards"
  curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/search?type=dash-db" | python3 -c 'import json,sys;[print("  %s  uid=%s  url=%s" % (d["title"], d["uid"], d["url"])) for d in json.load(sys.stdin)]'
  for uid in ubuntu-order-api microk8s-pod-logs; do
    curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/dashboards/uid/$uid" | python3 -c '
import json,sys; d=json.load(sys.stdin)["dashboard"]
ps=[p for p in d["panels"] if p["type"]!="row"]
print("\n  %s: %d panels" % (d["title"], len(ps)))
for p in ps: print("   - [%s] %s" % (p["type"], p["title"]))'
  done
  hdr "Alert rules (state)"
  curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/prometheus/grafana/api/v1/rules" | python3 -c '
import json,sys
for g in json.load(sys.stdin)["data"]["groups"]:
    for r in g["rules"]:
        print("  %-24s state=%-9s health=%s  for=%ss" % (r["name"], r["state"], r["health"], r.get("duration", 0)))'
  hdr "Contact point (address redacted) and notification policy"
  curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/v1/provisioning/contact-points" | python3 -c '
import json,sys
for c in json.load(sys.stdin):
    if c["name"]=="email-oncall":
        s=dict(c["settings"]); s["addresses"]="***redacted***"
        print("  name:",c["name"]," type:",c["type"]," settings:",s)'
  curl -fsS -u "$GF_AUTH" "$GRAFANA_URL/api/v1/provisioning/policies" | python3 -c '
import json,sys; p=json.load(sys.stdin)
print("  policy: receiver=%s group_by=%s group_wait=%s group_interval=%s repeat_interval=%s" % (p["receiver"],p.get("group_by"),p.get("group_wait"),p.get("group_interval"),p.get("repeat_interval")))'
  hdr "SMTP settings in the Grafana container (secrets masked)"
  $COMPOSE exec -T grafana env | grep -E '^GF_SMTP_' | sed -E 's/^(GF_SMTP_(PASSWORD|USER))=.+/\1=***redacted***/' | sort
} 2>&1 | tee evidence/06-grafana-and-alerting.txt
