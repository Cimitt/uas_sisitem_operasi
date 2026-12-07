#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

error_handler() {
    local line_no=$1
    local last_command=$2
    echo "[TEST FAILED] Perintah '$last_command' gagal di baris $line_no!" >&2
    exit 1
}
trap 'error_handler ${LINENO} "$BASH_COMMAND"' ERR
trap 'echo "[INFO] Pengujian dihentikan."; exit 130' INT TERM

echo "=== [1/5] Verifikasi Status Layanan Systemd ==="
systemctl is-active --quiet mariadb.service && echo "[PASS] mariadb.service aktif"
systemctl is-active --quiet webapp.service && echo "[PASS] webapp.service aktif"
systemctl is-active --quiet nginx.service && echo "[PASS] nginx.service aktif"

echo "=== [2/5] Verifikasi Isolasi Loopback Port (Backend 8000 & DB 3306) ==="
sudo ss -tulpn | grep -E "127\.0\.0\.1:(8000|3306)"

echo "=== [3/5] Smoke Test End-to-End via Nginx Reverse Proxy (Port 80) ==="
RESPONSE="$(curl -fsS http://127.0.0.1/)"
echo "$RESPONSE"
echo "$RESPONSE" | grep -q '"status": "healthy"' && echo "[PASS] End-to-End HTTP -> App -> MariaDB sukses!"

echo "=== [4/5] Uji Self-Healing (Auto-Restart setelah SIGKILL - Slide 16) ==="
OLD_PID="$(systemctl show --property MainPID --value webapp.service)"
echo "[INFO] Mengirim kill -9 ke MainPID lama: $OLD_PID"
sudo kill -9 "$OLD_PID"
sleep 6
NEW_PID="$(systemctl show --property MainPID --value webapp.service)"
systemctl is-active --quiet webapp.service
echo "[PASS] Self-healing sukses! webapp.service bangkit kembali dengan PID baru: $NEW_PID"

echo "=== [5/5] Audit Exposure Score Systemd Sandboxing (Slide 14) ==="
systemd-analyze security webapp.service | tail -n 3
