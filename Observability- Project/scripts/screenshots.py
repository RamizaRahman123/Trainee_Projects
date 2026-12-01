"""Capture evidence screenshots from the live stack with headless Chromium (Playwright).

Run through scripts/capture-screenshots.sh (uses the official Playwright container with
--network host, so it reaches the 127.0.0.1-only endpoints). Credentials come from the
environment and are never rendered into the images.
"""

import html
import json
import os
import pathlib
import sys
import urllib.parse
import urllib.request

from playwright.sync_api import sync_playwright

OUT = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else "evidence")
G = os.environ.get("GRAFANA_URL", "http://127.0.0.1:3000")
P = os.environ.get("PROM_URL", "http://127.0.0.1:9090")
M = os.environ.get("MAILPIT_URL", "http://127.0.0.1:8025")
A = os.environ.get("APP_URL", "http://127.0.0.1:8000")
USER, PASSWORD = os.environ["GF_ADMIN_USER"], os.environ["GF_ADMIN_PASSWORD"]


def explore_url(expr, frm="now-15m"):
    panes = {"a": {"datasource": "loki",
                   "queries": [{"refId": "A", "expr": expr, "queryType": "range",
                                "datasource": {"type": "loki", "uid": "loki"}}],
                   "range": {"from": frm, "to": "now"}}}
    return f"{G}/explore?schemaVersion=1&orgId=1&panes={urllib.parse.quote(json.dumps(panes))}"


def text_page(title, body):
    return (f"<html><body style='background:#111217;color:#d8d9da;font:13px/1.35 monospace;"
            f"padding:16px'><h3 style='color:#6e9fff;font-family:sans-serif'>{html.escape(title)}"
            f"</h3><pre style='white-space:pre-wrap'>{html.escape(body)}</pre></body></html>")


def shot(page, url, name, wait_ms=6000, full=False, selector=None):
    page.goto(url, wait_until="domcontentloaded")
    page.wait_for_timeout(wait_ms)
    target = page.locator(selector).first if selector else page
    target.screenshot(path=str(OUT / name), **({} if selector else {"full_page": full}))
    print("saved", OUT / name)


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    with sync_playwright() as pw:
        browser = pw.chromium.launch()
        ctx = browser.new_context(viewport={"width": 1680, "height": 1050},
                                  http_credentials={"username": USER, "password": PASSWORD},
                                  color_scheme="dark", locale="en-US", timezone_id="UTC")
        page = ctx.new_page()

        # Grafana: basic auth via http_credentials; fall back to the login form if shown
        page.goto(f"{G}/login")
        page.wait_for_timeout(3000)
        if page.locator("input[name=user]").count():  # basic auth usually logs in already
            page.fill("input[name=user]", USER)
            page.fill("input[name=password]", PASSWORD)
            page.click("button[type=submit]")
            page.wait_for_timeout(3000)

        page.set_viewport_size({"width": 1680, "height": 1900})
        shot(page, f"{G}/d/ubuntu-order-api?orgId=1&from=now-30m&to=now&kiosk", "grafana-metrics.png", 9000)
        page.set_viewport_size({"width": 1680, "height": 1650})
        shot(page, f"{G}/d/microk8s-pod-logs?orgId=1&from=now-30m&to=now&kiosk", "grafana-k8s-logs-dashboard.png", 8000)
        page.set_viewport_size({"width": 1680, "height": 1050})
        shot(page, explore_url('{namespace="order-workload", container="worker"} |~ "level=(ERROR|WARNING)"'),
             "kubernetes-logs.png", 8000)
        shot(page, explore_url('{namespace="order-workload", pod=~"order-worker.*"}'),
             "kubernetes-logs-all-streams.png", 8000)
        shot(page, f"{G}/alerting/list?view=list&search=namespace:%22Observability%20Alerts%22", "grafana-alert-rules.png", 6000)
        for uid in ("order-api-target-down", "order-api-high-error-rate"):
            shot(page, f"{G}/alerting/grafana/{uid}/view?tab=query", f"grafana-alert-rule-{uid}.png", 6000)
            shot(page, f"{G}/alerting/grafana/{uid}/view?tab=history", f"grafana-alert-history-{uid}.png", 7000)
        shot(page, f"{G}/alerting/notifications", "grafana-contact-point.png", 5000)
        shot(page, f"{G}/alerting/routes", "grafana-notification-policy.png", 5000)

        # Order API web console: click a few scenario buttons, then capture
        page.set_viewport_size({"width": 1400, "height": 1300})
        page.goto(f"{A}/", wait_until="domcontentloaded")
        page.wait_for_timeout(2000)
        page.click("button[type=submit]")
        page.click("[data-scenario=burst]")
        page.wait_for_timeout(2500)
        page.click("[data-scenario=invalid]")
        page.wait_for_timeout(800)
        page.click("[data-scenario=fail]")
        page.wait_for_timeout(4000)
        page.screenshot(path=str(OUT / "order-api-console.png"), full_page=True); print("saved order-api-console.png")
        page.set_viewport_size({"width": 1680, "height": 1050})

        # Prometheus targets
        shot(page, f"{P}/targets", "prometheus-targets.png", 4000, full=True)
        q = urllib.parse.quote(
            'histogram_quantile(0.95, sum by (le) (rate(http_request_duration_seconds_bucket{job="order-api"}[1m])))')
        shot(page, f"{P}/query?g0.expr={q}&g0.tab=graph&g0.range_input=30m", "prometheus-p95-query.png", 4000)

        # Received alert e-mails in the Mailpit test inbox
        msgs = json.load(urllib.request.urlopen(f"{M}/api/v1/messages?limit=20"))["messages"]
        shot(page, f"{M}/", "email-inbox.png", 3000)
        firing = next((m for m in msgs if m["Subject"].startswith("[FIRING]")), None)
        if firing:
            shot(page, f"{M}/view/{firing['ID']}", "email-alert.png", 4000)

        # Terminal-style evidence rendered as images
        metrics = urllib.request.urlopen(f"{A}/metrics").read().decode()
        keep = [l for l in metrics.splitlines()
                if l.startswith(("# HELP http_", "# TYPE http_", "http_", "# HELP orders_", "# TYPE orders_", "orders_"))]
        page.set_content(text_page(f"GET {A}/metrics (custom metrics)", "\n".join(keep[:90])))
        page.screenshot(path=str(OUT / "app-metrics.png"), full_page=True); print("saved app-metrics.png")
        for src, name, title in [("01-environment.txt", "compose-and-cluster.png", "Environment, Compose and MicroK8s"),
                                 ("04-promql-and-crosschecks.txt", "promql-crosschecks.png", "PromQL results and Ubuntu cross-checks"),
                                 ("05-kubernetes-logs.txt", "kubectl-logs-vs-loki.png", "kubectl logs vs Loki (LogQL)")]:
            p = OUT / src
            if p.exists():
                page.set_content(text_page(title, p.read_text()[:20000]))
                page.screenshot(path=str(OUT / name), full_page=True); print("saved", name)
        browser.close()


if __name__ == "__main__":
    main()
