#!/usr/bin/env python3
import json
import logging
import os
import socket
import threading
import time
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import pymysql

APP_PORT = int(os.environ.get("APP_PORT", "8000"))
DB_HOST = os.environ.get("DB_HOST", "127.0.0.1")
DB_PORT = int(os.environ.get("DB_PORT", "3306"))
DB_NAME = os.environ.get("DB_NAME", "webapp_db")
DB_USER = os.environ.get("DB_USER", "webapp_user")
DB_PASS = os.environ.get("DB_PASS", "")

DATA_FILE = Path("/var/www/webapp/data/hits.json")
LOG_FILE = Path("/var/log/webapp/app.log")
HOSTNAME = socket.gethostname()

logging.basicConfig(
    filename=str(LOG_FILE),
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)

_hits_lock = threading.Lock()
_db_lock = threading.Lock()
_hits_count = 0
_db_cache = {"ts": 0.0, "ok": False, "info": None}

if DATA_FILE.exists():
    try:
        _hits_count = int(json.loads(DATA_FILE.read_text(encoding="utf-8")).get("hits", 0))
    except Exception:
        _hits_count = 0


def check_db():
    now = time.monotonic()
    if _db_cache["ok"] and (now - _db_cache["ts"]) < 0.5:
        return _db_cache["info"]

    with _db_lock:
        now = time.monotonic()
        if _db_cache["ok"] and (now - _db_cache["ts"]) < 0.5:
            return _db_cache["info"]
        try:
            conn = pymysql.connect(
                host=DB_HOST,
                port=DB_PORT,
                user=DB_USER,
                password=DB_PASS,
                database=DB_NAME,
                connect_timeout=1,
                read_timeout=1,
                write_timeout=1,
            )
            try:
                with conn.cursor() as cur:
                    cur.execute("SELECT VERSION();")
                    version = cur.fetchone()[0]
                info = {"connected": True, "version": version}
                _db_cache["ts"] = time.monotonic()
                _db_cache["ok"] = True
                _db_cache["info"] = info
                return info
            finally:
                conn.close()
        except Exception as exc:
            _db_cache["ok"] = False
            _db_cache["info"] = None
            logging.error("Database connection failure contained: %s", type(exc).__name__)
            raise RuntimeError("DB_UNAVAILABLE") from None


def increment_hits():
    global _hits_count
    with _hits_lock:
        _hits_count += 1
        current = _hits_count
        should_flush = (current <= 25) or (current % 100 == 0)
    if should_flush:
        try:
            DATA_FILE.write_text(json.dumps({"hits": current}), encoding="utf-8")
        except Exception:
            pass
    return current


class HighPerfServer(ThreadingHTTPServer):
    allow_reuse_address = True
    daemon_threads = True
    request_queue_size = 1024


class Handler(BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.1"

    def do_GET(self):
        client_ip = self.headers.get("X-Real-IP", self.client_address[0])
        proto = self.headers.get("X-Forwarded-Proto", "http")
        try:
            db_info = check_db()
            hits = increment_hits()
            status_code = 200
            payload = {
                "status": "healthy",
                "service": "Enterprise Multi-Tier Backend (UK5 Milestone 3)",
                "hostname": HOSTNAME,
                "pid": os.getpid(),
                "client_real_ip": client_ip,
                "forwarded_proto": proto,
                "total_hits": hits,
                "database": db_info,
                "timestamp": datetime.now(timezone.utc).isoformat(),
            }
            if hits <= 25 or hits % 250 == 0:
                logging.info("GET %s from %s -> 200 (hits=%d)", self.path, client_ip, hits)
        except Exception:
            # Failure Containment (Slide 16): Custom 503 ramah pengguna TANPA stack trace / kredensial
            status_code = 503
            payload = {
                "status": "service_unavailable",
                "code": 503,
                "message": "Layanan sedang dalam pemeliharaan sementara. Silakan coba beberapa saat lagi.",
            }
            logging.warning("GET %s from %s -> 503 (Clean maintenance response served)", self.path, client_ip)

        body = (json.dumps(payload) + "\n").encode("utf-8")
        self.send_response(status_code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        return


if __name__ == "__main__":
    server = HighPerfServer(("127.0.0.1", APP_PORT), Handler)
    logging.info("Starting threaded backend on 127.0.0.1:%d (PID %d)", APP_PORT, os.getpid())
    server.serve_forever()
