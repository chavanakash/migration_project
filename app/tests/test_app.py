"""Tests that run without a database (CI has none)."""
import sys
from pathlib import Path

import pytest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "src"))

import app as app_module


@pytest.fixture()
def client():
    app_module.app.config["TESTING"] = True
    return app_module.app.test_client()


def test_healthz_does_not_need_db(client):
    resp = client.get("/healthz")
    assert resp.status_code == 200
    assert resp.get_json() == {"status": "ok"}


def test_index_reports_version(client):
    body = client.get("/").get_json()
    assert body["service"] == "urlshort"
    assert "served_by" in body


@pytest.mark.parametrize("url", ["", "ftp://x.com", "not-a-url", "http://"])
def test_create_rejects_bad_urls(client, url):
    assert client.post("/api/links", json={"url": url}).status_code == 400


def test_read_only_blocks_writes(client, monkeypatch):
    monkeypatch.setattr(app_module, "READ_ONLY", True)
    assert client.post("/api/links", json={"url": "https://example.com"}).status_code == 503


def test_metrics_exposed(client):
    client.get("/healthz")
    resp = client.get("/metrics")
    assert resp.status_code == 200
    assert b"http_requests_total" in resp.data
