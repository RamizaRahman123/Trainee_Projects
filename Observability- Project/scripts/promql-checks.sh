#!/usr/bin/env bash
# Run the five required PromQL expressions plus extra host readings, then
# cross-check Prometheus host values against Linux commands (free, df, uptime, nproc).
source "$(dirname "$0")/lib.sh"

hdr "Prometheus targets"
curl -fsS "$PROM_URL/api/v1/targets" | python3 -c '
import json, sys
for t in json.load(sys.stdin)["data"]["activeTargets"]:
    print("  job=%-11s instance=%-22s health=%-5s lastScrape=%s" % (t["labels"]["job"], t["labels"]["instance"], t["health"], t["lastScrape"][:19]))'

declare -A Q=(
  [1_cpu_percent]='100 * (1 - avg(rate(node_cpu_seconds_total{job="node",mode="idle"}[1m])))'
  [2_ram_percent]='100 * (1 - node_memory_MemAvailable_bytes{job="node"} / node_memory_MemTotal_bytes{job="node"})'
  [3_app_requests_per_second]='sum(rate(http_requests_total{job="order-api"}[1m]))'
  [4_app_5xx_error_ratio]='sum(rate(http_requests_total{job="order-api",status=~"5.."}[5m])) / clamp_min(sum(rate(http_requests_total{job="order-api"}[5m])), 1e-9)'
  [5_app_p95_latency_seconds]='histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{job="order-api"}[5m])))'
  [6_disk_root_used_percent]='100 * (1 - node_filesystem_avail_bytes{job="node",mountpoint="/"} / node_filesystem_size_bytes{job="node",mountpoint="/"})'
  [7_network_rx_bytes_per_second]='sum(rate(node_network_receive_bytes_total{job="node",device!~"lo|veth.*|cali.*|vxlan.*|docker.*|br-.*"}[1m]))'
  [8_uptime_seconds]='node_time_seconds{job="node"} - node_boot_time_seconds{job="node"}'
  [9_app_failure_ratio_all]='sum(rate(http_requests_total{job="order-api",outcome="failure"}[5m])) / clamp_min(sum(rate(http_requests_total{job="order-api"}[5m])), 1e-9)'
)
hdr "PromQL results ($(date -u +%FT%TZ))"
for k in $(printf '%s\n' "${!Q[@]}" | sort); do
  printf '\n  [%s]\n  %s\n  => ' "$k" "${Q[$k]}"
  promq "${Q[$k]}" | tr '\n' ' '
  echo
done

hdr "Cross-check 1: RAM (Prometheus vs free)"
prom_total=$(metric_value 'node_memory_MemTotal_bytes{job="node"}')
prom_avail=$(metric_value 'node_memory_MemAvailable_bytes{job="node"}')
free -b | sed 's/^/  /'
read -r _ os_total _ _ _ _ os_avail < <(free -b | awk '/^Mem:/')
python3 - "$prom_total" "$prom_avail" "$os_total" "$os_avail" <<'PY'
import sys
pt, pa, ot, oa = map(float, sys.argv[1:])
gib = 1024**3
print(f"  Prometheus: total={pt/gib:.2f} GiB available={pa/gib:.2f} GiB used%={100*(1-pa/pt):.1f}")
print(f"  free -b   : total={ot/gib:.2f} GiB available={oa/gib:.2f} GiB used%={100*(1-oa/ot):.1f}")
print(f"  difference in used%: {abs((1-pa/pt)-(1-oa/ot))*100:.2f} pp (sampling time difference only)")
PY

hdr "Cross-check 2: Root filesystem (Prometheus vs df)"
df -B1 / | sed 's/^/  /'
prom_size=$(metric_value 'node_filesystem_size_bytes{job="node",mountpoint="/"}')
prom_fav=$(metric_value 'node_filesystem_avail_bytes{job="node",mountpoint="/"}')
read -r _ df_size df_used df_avail _ < <(df -B1 / | tail -1)
python3 - "$prom_size" "$prom_fav" "$df_size" "$df_used" "$df_avail" <<'PY'
import sys, math
ps, pa, ds, du, da = map(float, sys.argv[1:])
gib = 1024**3
print(f"  Prometheus: size={ps/gib:.2f} GiB avail={pa/gib:.2f} GiB used%={100*(1-pa/ps):.1f}")
# df's Use% = used / (used + avail), rounded up
print(f"  df        : size={ds/gib:.2f} GiB avail={da/gib:.2f} GiB used%={100*(1-da/ds):.1f} (df Use% column={math.ceil(100*du/(du+da))}%)")
PY

hdr "Cross-check 3: Uptime (Prometheus vs uptime / /proc/uptime)"
uptime | sed 's/^/  /'
prom_up=$(metric_value 'node_time_seconds{job="node"} - node_boot_time_seconds{job="node"}')
os_up=$(cut -d' ' -f1 /proc/uptime)
python3 -c "print(f'  Prometheus uptime={float($prom_up)/3600:.3f} h   /proc/uptime={float($os_up)/3600:.3f} h')"

hdr "Cross-check 4: CPU cores and load (Prometheus vs nproc / uptime)"
echo "  nproc=$(nproc)  Prometheus cores=$(metric_value 'count(node_cpu_seconds_total{job="node",mode="idle"})')"
echo "  /proc/loadavg: $(cut -d' ' -f1-3 /proc/loadavg)   Prometheus node_load1=$(metric_value 'node_load1{job="node"}')"
