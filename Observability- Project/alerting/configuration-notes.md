# Alerting configuration notes

All alerting objects are **provisioned as code**, so they are reproducible and cannot drift through UI edits:

| Object | File |
|---|---|
| Alert rules | [grafana/provisioning/alerting/alert-rules.yaml](../grafana/provisioning/alerting/alert-rules.yaml) |
| Email contact point `email-oncall` | [grafana/provisioning/alerting/contact-points.yaml](../grafana/provisioning/alerting/contact-points.yaml) |
| Notification policy | [grafana/provisioning/alerting/notification-policies.yaml](../grafana/provisioning/alerting/notification-policies.yaml) |
| SMTP server and credentials | `.env` → `GF_SMTP_*` environment variables in [compose.yaml](../compose.yaml) |

## SMTP: how credentials are kept out of source control

* Grafana reads SMTP settings only from environment variables (`GF_SMTP_HOST`, `GF_SMTP_USER`, `GF_SMTP_PASSWORD`, …).
* Compose fills those from `.env`, which is listed in `.gitignore` and excluded by `scripts/package.sh`. Only `.env.example`, which holds placeholders, is committed.
* The recipient comes from `ALERT_EMAIL_TO` and is expanded by Grafana's provisioning (`addresses: ${ALERT_EMAIL_TO}`).
* Evidence scripts mask `GF_SMTP_USER`, `GF_SMTP_PASSWORD`, the admin password and the recipient address.
* Optional hardening: Grafana also accepts `GF_SMTP_PASSWORD__FILE=/run/secrets/smtp_password`, so you can use a Docker secret in place of a variable.

### Default: Mailpit test inbox

The stack includes [Mailpit](https://mailpit.axllent.org/), a local SMTP server with a web inbox, as the **designated test inbox**. Grafana sends real SMTP to `mailpit:1025` on the internal Docker network. The inbox is at <http://127.0.0.1:8025>, bound to localhost only. You need no external account, and test mail never leaves the laptop.

### Switching to a real mailbox (Gmail)

1. Turn on 2-Step Verification for the Google account. Then create an **App Password** at <https://myaccount.google.com/apppasswords> (name it, for example, "Grafana").
2. Run the helper, then paste the 16-character App Password when it asks. The input is hidden.
   ```bash
   scripts/configure-gmail.sh you@gmail.com
   ```
   It writes `SMTP_HOST=smtp.gmail.com:587`, `SMTP_USER`, `SMTP_PASSWORD`, `SMTP_FROM_ADDRESS`, `SMTP_STARTTLS_POLICY=MandatoryStartTLS` and `ALERT_EMAIL_TO` into `.env` only. That file is git-ignored and chmod 600, and the previous version is kept as `.env.bak`. The script then recreates Grafana and sends a **test email** through the `email-oncall` contact point.
3. `scripts/configure-gmail.sh --test` re-sends the test email. `scripts/configure-gmail.sh --mailpit` switches back to the local inbox.

Gmail notes: the first message can land in **Spam**, so mark it "Not spam". If the test fails with `535 Username and Password not accepted`, the App Password is wrong or 2-Step Verification is off.

## Notification policy

| Setting | Value | Why |
|---|---|---|
| Receiver | `email-oncall` | Every alert in this lab goes to the on-call inbox. |
| group_by | `grafana_folder`, `alertname` | One email per alert type, not one per instance. |
| group_wait | 30s | Batches alerts that start together, but still notifies quickly. |
| group_interval | 2m | Minimum gap between updates for a group that is already notified. |
| repeat_interval | 4h | Re-notify while the alert keeps firing, without spamming. |

A child route for `alertname=OrderApiWrongEndpoint` uses `group_wait 5s` and `group_interval 10s`. That way the interactive wrong-API demo emails both FIRING and RESOLVED within seconds of the state change.

Grafana also sends a **RESOLVED** email when the condition clears (`disableResolveMessage: false`).

## Alert rules

Rules are evaluated every 30 s (host rule: every 1 m). Each rule uses three steps: A is a PromQL instant query, B reduces it to the last value, and C applies the threshold.

### 1. `OrderApiTargetDown` (severity: critical)

| | |
|---|---|
| Query | `max(up{job="order-api"})` |
| Threshold | `< 1`: Prometheus cannot scrape the Order API. |
| Pending period (`for`) | **1 minute**, which is 4 failed scrapes at 15 s. This ignores a single slow scrape or a quick restart. |
| No data | treated as **Alerting**: if the series disappears, the target is gone. |
| Recipient | `ALERT_EMAIL_TO` through contact point `email-oncall` |
| Operator action | 1) `docker compose ps order-api` 2) `docker compose logs --tail=100 order-api` 3) `docker compose up -d order-api` 4) check `curl 127.0.0.1:8000/health` 5) check that the Grafana target panel shows UP again and that a RESOLVED email arrives. |

### 2. `OrderApiHighErrorRate` (severity: warning)

| | |
|---|---|
| Query | `sum(rate(http_requests_total{job="order-api",status=~"5.."}[2m])) / clamp_min(sum(rate(http_requests_total{job="order-api"}[2m])), 1e-9)` |
| Threshold | `> 0.05`: more than 5% of requests return HTTP 5xx. 4xx validation errors are client mistakes, so they are excluded. |
| Pending period | **2 minutes** of sustained errors. Short bursts do not page anyone. |
| No data | **OK**: no traffic is not an error. |
| Operator action | Open *MicroK8s Pod Logs* or Explore with `{namespace="order-workload"} \|= "level=ERROR"`, and check `docker compose logs order-api`. Roll back the last change, or set `APP_CHAOS_ERROR_RATE=0`. |

The background worker sends one simulated failure every 50 orders (about 2% of its traffic). That stays below the 5% threshold, so the rule stays quiet in normal operation.

### 3. `OrderApiWrongEndpoint` (severity: warning): wrong API called manually

| | |
|---|---|
| Query | `sum(increase(http_requests_total{job="order-api",status=~"404\|405"}[45s]))`, evaluated **every 10 s** in its own rule group |
| Threshold | `> 0.5`: at least one call to a path that does not exist (404, for example `/api/order`) or with a wrong method (405, for example `DELETE /api/orders`). |
| Pending period | **0 s**: fires on the first evaluation that sees a wrong call. The FIRING email arrives about **15-25 s** after the wrong call. |
| Resolves | Automatically, once **no wrong call has been made for about 45 s**, in other words once the client uses the correct API again. The RESOLVED email arrives about **45-60 s** after the last wrong call. |
| No data | OK |
| Operator action | Find the wrong path with `docker compose logs --since 10m order-api \| grep -E "status=40(4\|5)"`, then correct the client URL or method. |

How to trigger it manually:

* **Web console** <http://localhost:8000/>: change *API path* to `/api/order` and click **Place order** (HTTP 404). The FIRING email follows. Change the path back to `/api/orders` and keep placing orders. The RESOLVED email follows within about 1 minute.
* **Terminal**:
  ```bash
  curl -X POST localhost:8000/api/order  -H 'Content-Type: application/json' -d '{"item":"book","quantity":1}'   # wrong  -> 404
  curl -X POST localhost:8000/api/orders -H 'Content-Type: application/json' -d '{"item":"book","quantity":1}'   # correct -> 201
  ```
* **Automated**: `scripts/trigger-alert.sh wrong-api`. The run in `evidence/09-alert-wrong-api.txt` was recorded with the earlier, slower settings.

Measured with the current settings (17 Nov 2026, UTC): wrong call at 20:45:37, rule Alerting at 20:45:50 (+13 s), Normal at 20:46:20 (+43 s). A second run: 20:49:58, then 20:50:10 (+12 s), then 20:50:40 (+42 s).

The app answers `/favicon.ico` with 204, so a browser opening the console never counts as a wrong call. The 404/405 counters are pre-created at 0, so the very first wrong call shows up as an increase.

### 4. `HostHighCpu` (severity: warning)

CPU above 90% for 5 minutes on the Ubuntu host. Find the process with `top` or `htop`.

## Running the alert tests

```bash
scripts/trigger-alert.sh target-down   # stops order-api, waits for FIRING + email, restarts, waits for RESOLVED + email
scripts/trigger-alert.sh error-rate    # ~30% HTTP 500 traffic until OrderApiHighErrorRate fires and emails
scripts/trigger-alert.sh wrong-api     # POST /api/order (404) until FIRING, then POST /api/orders until RESOLVED
```

Recorded results are in `evidence/07-alert-target-down.txt` and `evidence/08-alert-high-error-rate.txt`. The screenshots are `evidence/email-alert.png`, `evidence/email-inbox.png` and `evidence/grafana-alert-history-*.png`.

Timeline of the recorded target-down test (UTC, 17 Nov 2026):

| Time | Event |
|---|---|
| 19:03:14 | `docker compose stop order-api` |
| 19:03:30 | Rule Normal → **Pending** |
| 19:04:30 | Rule Pending → **Alerting** (after `for: 1m`) |
| 19:05:05 | Email `[FIRING] OrderApiTargetDown (1 alert)` received |
| 19:05:16 | `docker compose start order-api` |
| 19:05:30 | Rule Alerting → **Normal** |
| 19:07:05 | Email `[RESOLVED] OrderApiTargetDown (1 alert)` received |
