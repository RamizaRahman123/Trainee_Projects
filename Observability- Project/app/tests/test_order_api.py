"""Unit tests for the Order API and its Prometheus instrumentation."""

import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "src"))
os.environ.setdefault("BASE_LATENCY_MS", "0")

import pytest  # noqa: E402
from prometheus_client import REGISTRY  # noqa: E402

import order_api  # noqa: E402


@pytest.fixture()
def client():
    order_api.app.config["TESTING"] = True
    with order_api.app.test_client() as c:
        yield c


def metric(name, **labels):
    return REGISTRY.get_sample_value(name, labels) or 0.0


def test_health(client):
    r = client.get("/health")
    assert r.status_code == 200
    assert r.get_json()["status"] == "ok"


def test_create_order_success_updates_metrics(client):
    before_req = metric("http_requests_total", method="POST", endpoint="/api/orders",
                        status="201", outcome="success")
    before_biz = metric("orders_created_total", category="books")
    before_hist = metric("http_request_duration_seconds_count", method="POST",
                         endpoint="/api/orders")

    r = client.post("/api/orders", json={"item": "novel", "quantity": 2, "price": 5})
    assert r.status_code == 201
    assert r.get_json()["quantity"] == 2

    assert metric("http_requests_total", method="POST", endpoint="/api/orders",
                  status="201", outcome="success") == before_req + 1
    assert metric("orders_created_total", category="books") == before_biz + 1
    assert metric("http_request_duration_seconds_count", method="POST",
                  endpoint="/api/orders") == before_hist + 1


@pytest.mark.parametrize("body", [
    {"quantity": 1},
    {"item": "x", "quantity": 0},
    {"item": "x", "quantity": "2"},
    {"item": "x", "quantity": 1, "price": -1},
    ["not", "an", "object"],
])
def test_validation_failure(client, body):
    before = metric("orders_failed_total", reason="validation")
    r = client.post("/api/orders", json=body)
    assert r.status_code == 400
    assert metric("orders_failed_total", reason="validation") == before + 1


def test_simulated_failure(client):
    before = metric("orders_failed_total", reason="internal_error")
    before_5xx = metric("http_requests_total", method="POST", endpoint="/api/orders",
                        status="500", outcome="failure")
    r = client.post("/api/orders", json={"item": "x", "quantity": 1},
                    headers={"X-Simulate-Failure": "true"})
    assert r.status_code == 500
    assert metric("orders_failed_total", reason="internal_error") == before + 1
    assert metric("http_requests_total", method="POST", endpoint="/api/orders",
                  status="500", outcome="failure") == before_5xx + 1


def test_unknown_paths_use_bounded_label(client):
    for i in range(3):
        assert client.get(f"/random/{i}").status_code == 404
    assert metric("http_requests_total", method="GET", endpoint="other",
                  status="404", outcome="failure") >= 3
    assert metric("http_requests_total", method="GET", endpoint="/random/0",
                  status="404", outcome="failure") == 0


def test_metrics_endpoint_exposes_custom_metrics(client):
    client.post("/api/orders", json={"item": "x", "quantity": 1})
    body = client.get("/metrics").get_data(as_text=True)
    for name in ("http_requests_total", "http_request_duration_seconds_bucket",
                 "orders_created_total", "orders_failed_total", "orders_value_usd_total"):
        assert name in body


def test_web_console_is_served(client):
    r = client.get("/")
    assert r.status_code == 200
    assert "text/html" in r.content_type
    assert b"Order API Console" in r.data
    assert metric("http_requests_total", method="GET", endpoint="/",
                  status="200", outcome="success") >= 1


def test_wrong_api_calls_are_counted_as_404_405(client):
    before_404 = metric("http_requests_total", method="POST", endpoint="other",
                        status="404", outcome="failure")
    before_405 = metric("http_requests_total", method="DELETE", endpoint="/api/orders",
                        status="405", outcome="failure")
    assert client.post("/api/order", json={"item": "x", "quantity": 1}).status_code == 404
    assert client.delete("/api/orders").status_code == 405
    assert metric("http_requests_total", method="POST", endpoint="other",
                  status="404", outcome="failure") == before_404 + 1
    assert metric("http_requests_total", method="DELETE", endpoint="/api/orders",
                  status="405", outcome="failure") == before_405 + 1


def test_favicon_is_not_a_wrong_api_call(client):
    assert client.get("/favicon.ico").status_code == 204
