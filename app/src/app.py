"""urlshort - a tiny URL shortener used as the workload for the migration lab.

Deliberately boring: the interesting part of this project is the infrastructure.
Design choices that matter for the migration are called out inline.
"""
import os
import secrets
import socket
import string
import threading
import time
from urllib.parse import urlparse

from flask import Flask, Response, g, jsonify, redirect, request
from prometheus_client import (
    CONTENT_TYPE_LATEST,
    Counter,
    Gauge,
    Histogram,
    generate_latest,
)
from psycopg_pool import ConnectionPool

APP_VERSION = os.getenv("APP_VERSION", "dev")
# Which stack served the request (vm / compose / k8s). Stored on every row so
# you can see where writes landed during the cutover.
SERVED_BY = os.getenv("SERVED_BY", socket.gethostname())
# Write freeze used during the database cutover: reads keep working, writes get 503.
READ_ONLY = os.getenv("READ_ONLY", "false").lower() == "true"

CODE_ALPHABET = string.ascii_letters + string.digits

# Primary key is a random text code, NOT a SERIAL. Logical replication does not
# replicate sequences, so a SERIAL id would collide after the database cutover.
SCHEMA = """
CREATE TABLE IF NOT EXISTS links (
    code        TEXT PRIMARY KEY,
    url         TEXT NOT NULL,
    served_by   TEXT NOT NULL,
    created_at  TIMESTAMPTZ NOT NULL DEFAULT now()
);
"""

REQUESTS = Counter("http_requests_total", "HTTP requests", ["method", "endpoint", "status"])
LATENCY = Histogram("http_request_duration_seconds", "Request latency", ["endpoint"])
INFO = Gauge("urlshort_info", "Build info", ["version", "served_by", "read_only"])
INFO.labels(APP_VERSION, SERVED_BY, str(READ_ONLY).lower()).set(1)

app = Flask(__name__)
_pool = None
_pool_lock = threading.Lock()


def conninfo():
    if os.getenv("DATABASE_URL"):
        return os.environ["DATABASE_URL"]
    return (
        f"host={os.getenv('DB_HOST', 'localhost')} port={os.getenv('DB_PORT', '5432')} "
        f"dbname={os.getenv('DB_NAME', 'urlshort')} user={os.getenv('DB_USER', 'urlshort')} "
        f"password={os.getenv('DB_PASSWORD', '')} connect_timeout=3"
    )


def pool():
    """Open the pool lazily so the process starts (and /healthz passes) without a DB."""
    global _pool
    with _pool_lock:
        if _pool is None:
            _pool = _open_pool()
    return _pool


def _open_pool():
    candidate = ConnectionPool(conninfo(), min_size=1, max_size=10, open=True, timeout=5)
    try:
        with candidate.connection() as conn:
            conn.execute(SCHEMA)
    except Exception:
        candidate.close()
        raise
    return candidate


@app.before_request
def _start_timer():
    g.start = time.perf_counter()


@app.after_request
def _record(resp):
    endpoint = request.url_rule.rule if request.url_rule else "unmatched"
    if endpoint != "/metrics":
        REQUESTS.labels(request.method, endpoint, resp.status_code).inc()
        LATENCY.labels(endpoint).observe(time.perf_counter() - g.start)
    resp.headers["X-Served-By"] = SERVED_BY
    return resp


@app.get("/")
def index():
    return jsonify(service="urlshort", version=APP_VERSION, served_by=SERVED_BY, read_only=READ_ONLY)


@app.get("/healthz")
def healthz():
    # Liveness: is the process alive? Never check dependencies here, or a DB
    # outage makes Kubernetes restart every pod for no benefit.
    return jsonify(status="ok")


@app.get("/readyz")
def readyz():
    # Readiness: can this instance serve traffic right now?
    try:
        with pool().connection() as conn:
            conn.execute("SELECT 1")
        return jsonify(status="ready")
    except Exception as exc:  # noqa: BLE001
        return jsonify(status="not-ready", error=str(exc)), 503


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), mimetype=CONTENT_TYPE_LATEST)


@app.post("/api/links")
def create_link():
    if READ_ONLY:
        return jsonify(error="read-only mode (migration in progress)"), 503
    url = (request.get_json(silent=True) or {}).get("url", "")
    parsed = urlparse(url)
    if parsed.scheme not in ("http", "https") or not parsed.netloc:
        return jsonify(error="url must be an absolute http(s) URL"), 400

    code = "".join(secrets.choice(CODE_ALPHABET) for _ in range(8))
    with pool().connection() as conn:
        conn.execute(
            "INSERT INTO links (code, url, served_by) VALUES (%s, %s, %s)", (code, url, SERVED_BY)
        )
    return jsonify(code=code, url=url, served_by=SERVED_BY), 201


@app.get("/api/links")
def list_links():
    with pool().connection() as conn:
        rows = conn.execute(
            "SELECT code, url, served_by, created_at FROM links ORDER BY created_at DESC LIMIT 50"
        ).fetchall()
    return jsonify([
        {"code": c, "url": u, "served_by": s, "created_at": t.isoformat()} for c, u, s, t in rows
    ])


@app.get("/api/stats")
def stats():
    with pool().connection() as conn:
        rows = conn.execute(
            "SELECT served_by, count(*) FROM links GROUP BY served_by ORDER BY 2 DESC"
        ).fetchall()
    return jsonify(total=sum(n for _, n in rows), by_stack=dict(rows))


@app.get("/<code>")
def follow(code):
    with pool().connection() as conn:
        row = conn.execute("SELECT url FROM links WHERE code = %s", (code,)).fetchone()
    if row is None:
        return jsonify(error="not found"), 404
    return redirect(row[0], code=302)


if __name__ == "__main__":
    app.run(host="0.0.0.0", port=int(os.getenv("PORT", "8000")))
