# System & Application Observability: Practical Assessment

A working, reproducible observability platform on one Ubuntu machine:

* **Metrics**: Node Exporter (real Ubuntu host) and an instrumented **Order API** feed Prometheus, which feeds Grafana.
* **Kubernetes logs**: a workload in **MicroK8s** writes to stdout/stderr. **Grafana Alloy** (in the cluster) sends the logs to **Loki** (in Docker Compose), and you query them in Grafana Explore and dashboards.
* **Email alerting**: Grafana alert rules (target down, high 5xx rate, wrong API called, host CPU) send email over SMTP. By default the emails arrive in a local test inbox (Mailpit). `scripts/configure-gmail.sh` switches delivery to a real Gmail inbox using an App Password stored only in `.env`.

Everything is configuration-as-code: data sources, dashboards, alert rules, contact point and notification policy are all provisioned. On a clean start nothing needs to be clicked in the UI.

---

## 1. Architecture

```
METRICS
  Ubuntu host ── node-exporter (host net/pid, rootfs ro) ──┐
  Order API  (Flask + prometheus_client)  /metrics ────────┼──► Prometheus ──► Grafana dashboards (PromQL)
                                                           │     scrape 15s       │
LOGS                                                       │                      │
  MicroK8s ─ order-worker pods (stdout/stderr)             │                      │
      │  kubelet writes /var/log/pods/…                    │                      │
      ▼                                                    │                      │
  Alloy DaemonSet ─ discovery.kubernetes → file tail → CRI parse → loki.write     │
      │  http://loki-gateway.monitoring.svc:3100  (selector-less Service)         │
      ▼                                                                           │
  172.17.0.1:3100 (docker0, host-local) ──► Loki (Compose) ──► Grafana Explore / log dashboard (LogQL)
                                                                                  │
ALERTS                                                                            ▼
  Grafana alert rules ──► contact point "email-oncall" ──► SMTP (GF_SMTP_* from .env) ──► Mailpit inbox
```

| Component | Runs in | Version | Exposure |
|---|---|---|---|
| Order API (Flask, gunicorn) | Compose `order-api` | 1.0.0 (Python 3.12) | 127.0.0.1:8000, 172.17.0.1:8000 |
| Prometheus | Compose | v3.5.0 | 127.0.0.1:9090 |
| Node Exporter | Compose, `network_mode: host` | v1.9.1 | 172.17.0.1:9100 only |
| Loki (single binary, filesystem) | Compose | 3.5.3 | 127.0.0.1:3100, 172.17.0.1:3100 |
| Grafana | Compose | 12.1.1 | 127.0.0.1:3000 |
| Mailpit (SMTP test inbox) | Compose | v1.27.7 | 127.0.0.1:8025 (UI). SMTP stays internal |
| MicroK8s | snap | v1.31.14 | n/a |
| Grafana Alloy | MicroK8s DaemonSet (Helm chart 1.16.0) | v1.22.0 | n/a |
| order-worker (log workload) | MicroK8s Deployment, ns `order-workload` | python:3.12-alpine | n/a |

### Networking: how cluster traffic reaches Loki

Loki runs in Docker, outside the cluster. Alloy pods have to push logs to it without Loki being published on a public interface:

1. Compose publishes Loki on **`PRIVATE_BIND_IP` (default `172.17.0.1`)**. This is the address of the `docker0` bridge. It is a host-local, non-routable address, so other machines on the LAN cannot reach it.
2. Pod traffic to a host address leaves the pod through Calico's host route and arrives on the host's INPUT path. Docker's DNAT rule then forwards `172.17.0.1:3100` to the Loki container.
3. [kubernetes/host-services.yaml](kubernetes/host-services.yaml) gives that address a stable in-cluster DNS name. It uses a **selector-less Service and an EndpointSlice**: `loki-gateway.monitoring.svc.cluster.local:3100 → 172.17.0.1:3100`. Alloy's config therefore never hard-codes an IP.
4. The same pattern exposes the Order API to the workload (`order-api.order-workload.svc:8000`). The worker's logs then describe real HTTP results.

`ss -ltnp` (in `evidence/01-environment.txt`) shows that no observability port listens on `0.0.0.0`.
If you use **ufw**, allow the pod network to reach the bridge address, for example: `sudo ufw allow in on vxlan.calico to 172.17.0.1 port 3100 proto tcp`.

### Repository layout

```
.
├── README.md                     ← this file
├── compose.yaml                  ← Prometheus, Grafana, Loki, Node Exporter, Order API, Mailpit
├── .env.example                  ← copy to .env (git-ignored): admin password, SMTP, recipient
├── .gitignore
├── app/                          ← Order API
│   ├── Dockerfile                  multi-stage: `test` stage runs pytest, `runtime` stage is the service
│   ├── src/order_api.py
│   ├── src/static/index.html       web console served at GET /
│   ├── tests/test_order_api.py     13 unit tests (metrics, validation, failures, bounded labels)
│   └── requirements*.txt
├── prometheus/prometheus.yml     ← scrape jobs: node, order-api (+ prometheus, loki self-monitoring)
├── loki/config.yml
├── kubernetes/
│   ├── namespace.yaml              order-workload, monitoring
│   ├── workload.yaml               order-worker Deployment + script ConfigMap
│   ├── host-services.yaml          selector-less Services → host (Loki, Order API)
│   └── alloy-values.yaml           Helm values incl. the full Alloy pipeline
├── grafana/
│   ├── provisioning/               datasources, dashboard provider, alerting (rules, contact point, policy)
│   ├── dashboards/                 provisioned dashboard JSON (source of truth)
│   └── exported-dashboards/        JSON exported from the running Grafana (scripts/export-dashboards.sh)
├── alerting/configuration-notes.md
├── scripts/                      ← setup, deploy, tests, evidence, cleanup (see §4)
└── evidence/                     ← text output and screenshots captured from the live system
```

---

## 2. Setup (reproducible)

### 2.1 Workstation tooling

```bash
scripts/setup-ubuntu.sh      # Docker Engine + compose plugin, MicroK8s 1.31, dns/hostpath-storage/helm3 addons
newgrp docker                # or log out/in so the docker/microk8s groups apply
```

Verify:

```bash
lsb_release -a
docker compose version
microk8s status --wait-ready
microk8s kubectl get nodes
```

> The scripts use plain `docker` and `microk8s` if your user is in those groups, and add `sudo` automatically otherwise.

### 2.2 Backend (Docker Compose)

```bash
cp .env.example .env
sed -i "s/^GF_ADMIN_PASSWORD=.*/GF_ADMIN_PASSWORD=$(openssl rand -hex 12)/" .env   # strong admin password
chmod 600 .env
docker build --target test ./app      # optional: run the unit tests
docker compose config -q && docker compose up -d --build
docker compose ps
```

What the Compose stack provides:

* **Named volumes** `prometheus-data`, `grafana-data`, `loki-data` and `mailpit-data`. Data survives `down`/`up`; see `evidence/02b-persistence-after-restart.txt`.
* `restart: unless-stopped` and healthchecks on order-api, loki and mailpit. Grafana waits for a healthy Loki.
* **Service discovery** through Docker DNS (`order-api:8000`, `loki:3100`). `extra_hosts` maps `ubuntu-host` to the host-network Node Exporter.
* Configuration comes from mounted files and `.env`. No secret appears in any tracked file.
* Node Exporter reads the **real host**: `pid: host`, `network_mode: host`, and `/` mounted read-only at `/host` with `--path.rootfs=/host`. It listens only on the private bind address.

### 2.3 Kubernetes (MicroK8s): workload and Alloy

```bash
scripts/deploy-k8s.sh
```

This applies the namespaces, the host Services, the `order-worker` Deployment, and then
`microk8s helm3 upgrade --install alloy grafana/alloy --version 1.16.0 -n monitoring -f kubernetes/alloy-values.yaml`.

If you change `PRIVATE_BIND_IP` in `.env`, the script rewrites the EndpointSlice addresses to match.

### 2.4 Access (localhost only)

| UI | URL | Login |
|---|---|---|
| Grafana | <http://127.0.0.1:3000> | `GF_ADMIN_USER` / `GF_ADMIN_PASSWORD` from `.env` |
| Prometheus | <http://127.0.0.1:9090/targets> | n/a |
| Mailpit test inbox | <http://127.0.0.1:8025> | n/a |
| **Order API web console** | <http://127.0.0.1:8000/> | n/a |

On a remote VM, use SSH port forwarding (for example `ssh -L 3000:127.0.0.1:3000 -L 9090:127.0.0.1:9090 -L 8025:127.0.0.1:8025 user@host`) or the VS Code *Ports* view. Do **not** rebind the ports to `0.0.0.0`.

---

## 3. The Order API

| Endpoint | Behaviour |
|---|---|
| `GET /` | **Web console** ([app/src/static/index.html](app/src/static/index.html)). Use it to place orders, run test scenarios (burst, slow, invalid, simulated 500), view live counters parsed from `/metrics`, and see recent orders. |
| `GET /health` | `{"status":"ok"}` |
| `POST /api/orders` | Body `{"item":"book","quantity":2,"price":9.5,"category":"books"}` returns **201**. An invalid body returns **400**. `X-Simulate-Failure: true` or `?fail=true` returns a **controlled 500**. `X-Simulate-Delay-Ms: 400` adds latency. |
| `GET /api/orders` | Last 100 orders (in memory) |
| `GET /metrics` | Prometheus exposition |

| Metric | Type | Labels (bounded) | Meaning |
|---|---|---|---|
| `http_requests_total` | counter | method, endpoint (route template or `other`), status, outcome (`success`/`failure`) | Requests handled |
| `http_request_duration_seconds` | histogram (5 ms to 5 s buckets) | method, endpoint | Request latency in **seconds** |
| `http_requests_in_flight` | gauge | n/a | Concurrent requests |
| `orders_created_total` | counter | category (4 known values + `other`) | **Business event**: orders created |
| `orders_failed_total` | counter | reason (`validation`/`internal_error`) | **Business event**: failed orders |
| `orders_value_usd_total` | counter | n/a | Order value in USD |

Label cardinality is bounded on purpose: unknown paths become `endpoint="other"` and unknown categories become `other`. Request IDs and order IDs appear only in logs, never in labels. `/metrics` scrapes are not counted as traffic. Gunicorn runs **one worker with 8 threads**, so the in-process counters are exact without multiprocess mode.

---

## 4. Verification and demo runbook

| Step | Command | Evidence |
|---|---|---|
| Environment, versions, cluster, compose | `scripts/collect-evidence.sh` | `evidence/01-environment.txt`, `02-docker-compose-config.txt`, `compose-and-cluster.png` |
| Persistence after restart | `docker compose down && docker compose up -d` | `evidence/02b-persistence-after-restart.txt` |
| Normal, burst and failure traffic, before/after metrics | `scripts/traffic-test.sh all` (or `normal`, `burst 60`, `failure 30`, `invalid`, `slow`) | `evidence/03-traffic-test.txt`, `app-metrics.png` |
| Targets UP, PromQL, Linux cross-checks | `scripts/promql-checks.sh` | `evidence/04-promql-and-crosschecks.txt`, `prometheus-targets.png`, `promql-crosschecks.png` |
| Kubernetes logs: kubectl vs Loki | `scripts/check-logs.sh` | `evidence/05-kubernetes-logs.txt`, `kubectl-logs-vs-loki.png`, `kubernetes-logs*.png` |
| Dashboards | Grafana → *Observability Assessment* folder | `grafana-metrics.png`, `grafana-k8s-logs-dashboard.png` |
| Alerting configuration | n/a | `evidence/06-grafana-and-alerting.txt`, `grafana-contact-point.png`, `grafana-notification-policy.png`, `grafana-alert-rule-*.png` |
| Email alert end-to-end | `scripts/trigger-alert.sh target-down`, `error-rate` and `wrong-api` | `evidence/07-*.txt`, `08-*.txt`, `09-*.txt`, `email-alert.png`, `email-inbox.png`, `grafana-alert-history-*.png` |
| Web console | <http://127.0.0.1:8000/> | `order-api-console.png` |
| Screenshots | `scripts/capture-screenshots.sh` (headless Chromium in the Playwright container) | `evidence/*.png` |

### 4.1 PromQL used (task 04)

| Signal | PromQL | Explanation |
|---|---|---|
| CPU % | `100 * (1 - avg(rate(node_cpu_seconds_total{job="node",mode="idle"}[1m])))` | Per-second idle fraction per core, averaged over cores. Busy = 1 − idle. |
| RAM % | `100 * (1 - node_memory_MemAvailable_bytes / node_memory_MemTotal_bytes)` | Uses *MemAvailable*, the same value as the `available` column of `free`. Reclaimable cache does not count as used. |
| Requests/s | `sum(rate(http_requests_total{job="order-api"}[1m]))` | Per-second increase of the counter. `rate` handles counter resets when the app restarts. |
| Error rate | `sum(rate(http_requests_total{job="order-api",status=~"5.."}[5m])) / clamp_min(sum(rate(http_requests_total{job="order-api"}[5m])), 1e-9)` | Share of 5xx responses. `clamp_min` avoids division by zero when there is no traffic. The dashboard also shows all failures (4xx+5xx) through `outcome="failure"`. |
| p95 latency | `histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{job="order-api"}[5m])))` | Aggregates bucket rates over all series, keeping `le`, then interpolates the 95th percentile. |
| Disk % | `100 * (1 - node_filesystem_avail_bytes{mountpoint="/"} / node_filesystem_size_bytes{mountpoint="/"})` | Matches `df` Use%, because `df` also uses blocks available to non-root users. |
| Uptime | `node_time_seconds - node_boot_time_seconds` | Same as `uptime` and `/proc/uptime`. |

Recorded cross-checks (`evidence/04-promql-and-crosschecks.txt`, 2026-11-17 19:20 UTC):

| Check | Prometheus | Linux | Result |
|---|---|---|---|
| RAM used % | 36.5% (4.82 GiB available of 7.59 GiB) | `free -b`: 36.9% (4.79 GiB available) | match (0.4 pp difference, sampled up to 15 s apart) |
| Root FS used % | 33.2% (25.18 GiB available of 37.70 GiB) | `df -B1 /`: 33.2% (Use% column rounds up to 34%) | match |
| Uptime | 3.365 h | `uptime` 3:21 / `/proc/uptime` 3.366 h | match |
| CPU cores / load1 | 2 / 0.25 | `nproc` = 2, `/proc/loadavg` 0.25 | match |

### 4.2 LogQL examples (task 05)

```logql
{namespace="order-workload"}                                        # all workload logs
{namespace="order-workload", pod="order-worker-<id>"}               # one pod
{namespace="order-workload", container="worker", stream="stderr"}   # stderr only
{namespace="order-workload"} |= "level=ERROR"                       # recent errors
sum by (pod) (count_over_time({namespace="order-workload"} |= "level=ERROR" [5m]))   # errors per pod
{namespace="kube-system", container="coredns"}                      # any other cluster pod
```

Labels attached by Alloy: `cluster`, `namespace`, `pod`, `container`, `app`, `node`, `job`, `stream` (stdout/stderr), and `level` when the line contains one. Line counts in Loki match `kubectl logs` exactly (checked for coredns: 172 = 172), so no line is duplicated or dropped.

### 4.3 Dashboards (task 06)

* **Ubuntu Host & Order API** (`ubuntu-order-api`, 17 panels): target UP/DOWN, uptime, orders created, order value, in-flight requests, **CPU %**, **RAM %**, **disk %** with disk I/O, **network throughput** (rx/tx bits/s), load vs cores, **requests/s**, **error rate %**, **p50/p95/p99 latency**, responses by status code, **business events** (created by category / failed by reason), and a latency heatmap.
* **MicroK8s Pod Logs (Loki)** (`microk8s-pod-logs`): namespace/pod/stream/search variables, log volume by namespace, errors per pod, recent stderr errors, and a full log panel.

### 4.4 What to show in the live demo (task 08)

0. **Web console**: open <http://localhost:8000/>. Every scenario below can also be run from its buttons.
1. **Normal request**: `scripts/traffic-test.sh normal 20`. You see about 2 req/s, HTTP 201 only, and p95 around 30–45 ms.
2. **Higher rate**: `scripts/traffic-test.sh burst 60`. Requests/s jumps to about 100+, CPU % and load rise on the host panels, and the latency heatmap fills.
3. **Controlled failure**: `scripts/traffic-test.sh failure 30` (or `trigger-alert.sh error-rate`). HTTP 500 shows up in *Responses by status code*, *Error rate %* goes above the 5% line, and `orders_failed_total{reason="internal_error"}` increases.
4. **Matching Kubernetes logs**: the workers log each simulated 500 as `level=ERROR … scenario=simulated_failure` on **stderr**. During the target-down test they log `order API unreachable … Connection refused`. Both appear in `kubectl logs` and in Grafana (`{namespace="order-workload"} |= "level=ERROR"`).
5. **Wrong-API alert (manual)**: on the web console set *API path* to `/api/order` and place an order (404). A FIRING email arrives about 20 s later. Set it back to `/api/orders`, and a RESOLVED email arrives within about 1 minute.
6. **Alert**: `scripts/trigger-alert.sh target-down`. The rule goes Pending → Alerting, the FIRING email arrives, the API recovers, and the RESOLVED email arrives. See [alerting/configuration-notes.md](alerting/configuration-notes.md).

---

## 5. Cleanup

```bash
scripts/cleanup.sh           # uninstall Alloy, delete K8s namespaces/resources, docker compose down (keeps volumes)
scripts/cleanup.sh --purge   # also delete volumes and the built image
```

## 6. Packaging the submission

```bash
scripts/package.sh <candidate-id>   # → ../<candidate-id>_observability.zip (excludes .env; refuses if a secret is found)
```

Or push to GitHub. `.gitignore` already excludes `.env`, `secrets/` and archives.

---

## 7. Deviations from the reference brief

| Brief | This implementation | Reason |
|---|---|---|
| Ubuntu 26.04 | **Ubuntu 24.04.5 LTS** (kernel 7.0, AWS VM) | Version available on the test machine. Nothing in the stack depends on the release. |
| "Test inbox" | **Mailpit**, a local SMTP server with a web inbox | Lets you show real SMTP delivery without putting credentials anywhere. You can switch to Gmail or any SMTP relay through `.env` (see alerting notes). |
| Loki reachable from cluster | Published on the docker0 address with a selector-less Service, not on a LAN IP or NodePort | Keeps Loki off public interfaces while giving Alloy a DNS name. |
| Alloy log collection | DaemonSet tailing `/var/log/pods` (CRI parser), not `loki.source.kubernetes` | Keeps the `stream` (stdout/stderr) label and does not load the API server. Pod discovery still comes from the Kubernetes API. |

## 8. Limitations and possible improvements

* **Single node, no HA**: Prometheus and Loki use local filesystem storage. For production, use object storage (S3/MinIO) for Loki and remote-write or Thanos/Mimir for Prometheus.
* **No authentication on Loki push**: the endpoint is reachable only from the host and pods. Production should add a gateway with basic auth or mTLS (Alloy `loki.write` supports both).
* **Cluster metrics** (kube-state-metrics, kubelet/cAdvisor) are not collected. Alloy could scrape them and remote-write to Prometheus to correlate pod restarts with logs.
* **Prometheus-native alerting** (Alertmanager) could replace Grafana-managed rules if the team prefers rules versioned next to the Prometheus config.
* **Traces**: adding OpenTelemetry to the Order API with Tempo would link a slow request's trace to its logs and metrics through the `request_id` that is already logged.
