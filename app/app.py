#!/usr/bin/env python3
import json
import logging
import os
import socket
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, HTTPServer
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

logging.basicConfig(
    filename=str(LOG_FILE),
    level=logging.INFO,
    format="%(asctime)s [%(levelname)s] %(message)s",
)


def check_db():
    conn = pymysql.connect(
        host=DB_HOST,
        port=DB_PORT,
        user=DB_USER,
        password=DB_PASS,
        database=DB_NAME,
        connect_timeout=3,
    )
    try:
        with conn.cursor() as cur:
            cur.execute("SELECT VERSION();")
            version = cur.fetchone()[0]
        return {"connected": True, "version": version}
    finally:
        conn.close()


def increment_hits():
    count = 0
    if DATA_FILE.exists():
        try:
            count = json.loads(DATA_FILE.read_text(encoding="utf-8")).get("hits", 0)
        except Exception:
            count = 0
    count += 1
    DATA_FILE.write_text(json.dumps({"hits": count}), encoding="utf-8")
    return count


class Handler(BaseHTTPRequestHandler):
    def do_GET(self):
        client_ip = self.headers.get("X-Real-IP", self.client_address[0])
        proto = self.headers.get("X-Forwarded-Proto", "http")
        try:
            db_info = check_db()
            hits = increment_hits()
            status_code = 200
            payload = {
                "status": "healthy",
                "service": "Enterprise Multi-Tier Backend (UK5 Milestone 2)",
                "hostname": socket.gethostname(),
                "pid": os.getpid(),
                "client_real_ip": client_ip,
                "forwarded_proto": proto,
                "total_hits": hits,
                "database": db_info,
                "timestamp": datetime.now(timezone.utc).isoformat(),
            }
        except Exception as exc:
            status_code = 500
            payload = {"status": "error", "detail": str(exc)}

        logging.info("GET %s from %s -> %s", self.path, client_ip, status_code)
        body = (json.dumps(payload, indent=2) + "\n").encode("utf-8")
        self.send_response(status_code)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def log_message(self, fmt, *args):
        return


if __name__ == "__main__":
    server = HTTPServer(("127.0.0.1", APP_PORT), Handler)
    logging.info("Starting backend on 127.0.0.1:%d (PID %d)", APP_PORT, os.getpid())
    server.serve_forever()
