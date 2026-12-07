#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

TEST_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
bash "$TEST_DIR/health_check.sh"

if [ "${1:-}" = "--full" ]; then
    echo "[FULL AUDIT] Memverifikasi endpoint HEAD /health & skema MariaDB..."
    curl -sI http://127.0.0.1/health | grep -E "HTTP/1.1 200" >/dev/null
    echo "[PASS] Endpoint HEAD http://127.0.0.1/health mengembalikan 200 OK"
    bash "$TEST_DIR/verify_db_records.sh"
fi
exit 0
