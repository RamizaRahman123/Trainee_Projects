"""Order API — a small, instrumented HTTP service for the observability assessment.

Endpoints
---------
GET  /             web console (static HTML: place orders, run test scenarios)
GET  /health        liveness/readiness probe
GET  /api/orders    list the most recent orders (in-memory)
POST /api/orders    create an order; supports a *controlled* failure for testing
GET  /metrics       Prometheus exposition format

Controlled failure modes (for demos/tests only):
  * header ``X-Simulate-Failure: true`` or query ``?fail=true``  -> HTTP 500
  * header ``X-Simulate-Delay-Ms: <0-3000>`` or ``?delay_ms=``   -> added latency
  * env ``CHAOS_ERROR_RATE`` (0.0-1.0)                          -> random HTTP 500s
Invalid payloads are rejected with HTTP 400 (counted as validation failures).
"""

from __future__ import annotations

import logging
import os
import random
import sys
import threading
import time
import uuid
from collections import deque

from flask import Flask, Response, g, jsonify, request
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Gauge,
    Histogram,
    Info,
    generate_latest,
)

APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
CHAOS_ERROR_RATE = float(os.getenv("CHAOS_ERROR_RATE", "0") or 0)
BASE_LATENCY_MS = int(os.getenv("BASE_LATENCY_MS", "20") or 0)

# Bounded label values: anything not in these sets is collapsed to "other".
KNOWN_ENDPOINTS = {"/", "/health", "/api/orders", "/metrics"}
KNOWN_CATEGORIES = {"books", "electronics", "grocery", "clothing"}
KNOWN_METHODS = {"GET", "POST", "PUT", "DELETE", "PATCH", "HEAD", "OPTIONS"}

# ---------------------------------------------------------------------------
# Prometheus metrics
# ---------------------------------------------------------------------------
HTTP_REQUESTS = Counter(
    "http_requests_total",
    "Total HTTP requests handled by the Order API.",
    ["method", "endpoint", "status", "outcome"],
)
HTTP_LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency in seconds.",
    ["method", "endpoint"],
    buckets=(0.005, 0.01, 0.025, 0.05, 0.075, 0.1, 0.25, 0.5, 0.75, 1.0, 2.5, 5.0),
)
IN_FLIGHT = Gauge("http_requests_in_flight", "HTTP requests currently being processed.")
ORDERS_CREATED = Counter(
    "orders_created_total", "Business event: orders successfully created.", ["category"]
)
ORDERS_FAILED = Counter(
    "orders_failed_total",
    "Business event: order creation attempts that failed.",
    ["reason"],  # validation | internal_error
)
ORDER_VALUE = Counter(
    "orders_value_usd_total", "Cumulative value of created orders in US dollars."
)
BUILD_INFO = Info("order_api_build", "Order API build information.")
BUILD_INFO.info({"version": APP_VERSION})

# Pre-create the "wrong API" series (unknown path / wrong method) at 0 so that Prometheus
# sees the very first wrong call as an increase (a series born at 1 has no increase).
for _method in ("GET", "POST", "PUT", "DELETE", "PATCH"):
    HTTP_REQUESTS.labels(_method, "other", "404", "failure")
    HTTP_REQUESTS.labels(_method, "/api/orders", "405", "failure")

# ---------------------------------------------------------------------------
# Logging: INFO/DEBUG -> stdout, WARNING+ -> stderr
# ---------------------------------------------------------------------------
log = logging.getLogger("order-api")
log.setLevel(logging.INFO)
_fmt = logging.Formatter(
    "ts=%(asctime)s level=%(levelname)s logger=%(name)s msg=\"%(message)s\""
)
_out = logging.StreamHandler(sys.stdout)
_out.setLevel(logging.DEBUG)
_out.addFilter(lambda r: r.levelno < logging.WARNING)
_out.setFormatter(_fmt)
_err = logging.StreamHandler(sys.stderr)
_err.setLevel(logging.WARNING)
_err.setFormatter(_fmt)
log.handlers = [_out, _err]
log.propagate = False

app = Flask(__name__)
_orders: deque = deque(maxlen=100)
_orders_lock = threading.Lock()


def _truthy(value: str | None) -> bool:
    return (value or "").strip().lower() in {"1", "true", "yes", "on"}


def _endpoint_label() -> str:
    rule = request.url_rule.rule if request.url_rule else request.path
    return rule if rule in KNOWN_ENDPOINTS else "other"


@app.before_request
def _start_timer():
    g.start = time.perf_counter()
    g.request_id = request.headers.get("X-Request-ID") or uuid.uuid4().hex[:12]
    IN_FLIGHT.inc()


@app.after_request
def _record(response):
    endpoint = _endpoint_label()
    method = request.method if request.method in KNOWN_METHODS else "other"
    elapsed = time.perf_counter() - g.get("start", time.perf_counter())
    outcome = "success" if response.status_code < 400 else "failure"
    if endpoint != "/metrics":  # don't let scrapes dominate the traffic numbers
        HTTP_REQUESTS.labels(method, endpoint, str(response.status_code), outcome).inc()
        HTTP_LATENCY.labels(method, endpoint).observe(elapsed)
        level = logging.INFO if response.status_code < 500 else logging.ERROR
        log.log(
            level,
            f"request_id={g.request_id} method={method} path={request.path} "
            f"status={response.status_code} duration_ms={elapsed * 1000:.1f}",
        )
    response.headers["X-Request-ID"] = g.request_id
    return response


@app.teardown_request
def _done(_exc):
    IN_FLIGHT.dec()


@app.errorhandler(404)
def _not_found(_e):
    return jsonify(error="not found"), 404


@app.errorhandler(405)
def _not_allowed(_e):
    return jsonify(error="method not allowed"), 405


@app.get("/")
def index():
    """Web console for placing orders and running the test scenarios."""
    return app.send_static_file("index.html")


@app.get("/favicon.ico")
def favicon():
    # Browsers ask for this automatically; answer 204 so it is never counted as a wrong API call.
    return "", 204


@app.get("/health")
def health():
    return jsonify(status="ok", version=APP_VERSION)


@app.get("/api/orders")
def list_orders():
    with _orders_lock:
        return jsonify(orders=list(_orders), count=len(_orders))


@app.post("/api/orders")
def create_order():
    # Simulated processing time so the latency histogram has a real shape.
    delay_ms = request.headers.get("X-Simulate-Delay-Ms") or request.args.get("delay_ms")
    extra = min(max(int(delay_ms), 0), 3000) if (delay_ms or "").isdigit() else 0
    time.sleep((BASE_LATENCY_MS * random.uniform(0.5, 1.5) + extra) / 1000)

    payload = request.get_json(silent=True)
    if not isinstance(payload, dict):
        ORDERS_FAILED.labels("validation").inc()
        log.warning(f"request_id={g.request_id} rejected order: body is not a JSON object")
        return jsonify(error="request body must be a JSON object"), 400

    item = payload.get("item")
    quantity = payload.get("quantity")
    price = payload.get("price", 9.99)
    category = str(payload.get("category", "books")).lower()
    errors = []
    if not isinstance(item, str) or not item.strip():
        errors.append("'item' must be a non-empty string")
    if not isinstance(quantity, int) or isinstance(quantity, bool) or not 1 <= quantity <= 1000:
        errors.append("'quantity' must be an integer between 1 and 1000")
    if not isinstance(price, (int, float)) or isinstance(price, bool) or price < 0:
        errors.append("'price' must be a non-negative number")
    if errors:
        ORDERS_FAILED.labels("validation").inc()
        log.warning(f"request_id={g.request_id} rejected order: {'; '.join(errors)}")
        return jsonify(error="validation failed", details=errors), 400

    simulate = _truthy(request.headers.get("X-Simulate-Failure")) or _truthy(
        request.args.get("fail")
    )
    if simulate or (CHAOS_ERROR_RATE > 0 and random.random() < CHAOS_ERROR_RATE):
        ORDERS_FAILED.labels("internal_error").inc()
        log.error(
            f"request_id={g.request_id} order processing failed: "
            f"{'simulated failure requested' if simulate else 'chaos error injected'}"
        )
        return jsonify(error="internal error while processing order"), 500

    order = {
        "id": uuid.uuid4().hex[:8],
        "item": item.strip()[:64],
        "quantity": quantity,
        "price": round(float(price), 2),
        "category": category if category in KNOWN_CATEGORIES else "other",
        "created_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    }
    with _orders_lock:
        _orders.appendleft(order)
    ORDERS_CREATED.labels(order["category"]).inc()
    ORDER_VALUE.inc(order["price"] * quantity)
    log.info(f"request_id={g.request_id} order created id={order['id']} category={order['category']}")
    return jsonify(order), 201


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)


if __name__ == "__main__":  # local development only; the container uses gunicorn
    app.run(host="127.0.0.1", port=8000)
