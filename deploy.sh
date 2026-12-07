#!/usr/bin/env bash
# Master Idempotent Installer - UK5 Milestone 2
set -euo pipefail
IFS=$'\n\t'

error_handler() {
    local line_no=$1
    local last_command=$2
    echo "[CRITICAL ERROR] (deploy.sh) Perintah '$last_command' gagal di baris $line_no!" >&2
    exit 1
}
trap 'error_handler ${LINENO} "$BASH_COMMAND"' ERR
trap 'echo "[INFO] Deployment dibatalkan oleh pengguna."; exit 130' INT TERM

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$PROJECT_ROOT/.env"

echo "============================================================"
echo " MEMULAI DEPLOYMENT OTOMATIS MULTI-TIER (IDEMPOTENT MODE)"
echo "============================================================"

# 1. Validasi keberadaan dan permission ketat (0600) file .env
if [ -f "$ENV_FILE" ]; then
    chmod 0600 "$ENV_FILE"
    set -a
    # shellcheck source=/dev/null
    source "$ENV_FILE"
    set +a
else
    echo "[ERROR] File .env tidak ditemukan! Salin terlebih dahulu dari env.example." >&2
    exit 1
fi

: "${APP_PORT:?Variabel APP_PORT wajib didefinisikan!}"
: "${DOMAIN_NAME:?Variabel DOMAIN_NAME wajib didefinisikan!}"
: "${DB_NAME:?Variabel DB_NAME wajib didefinisikan!}"
: "${DB_USER:?Variabel DB_USER wajib didefinisikan!}"
: "${DB_PASS:?Variabel DB_PASS wajib didefinisikan!}"

# 2. Jalankan rangkaian modul secara berurutan
bash "$PROJECT_ROOT/scripts/01_setup_users.sh"
bash "$PROJECT_ROOT/scripts/02_install_deps.sh"
bash "$PROJECT_ROOT/scripts/03_configure_sec.sh"

echo "============================================================"
echo " [SUCCESS] DEPLOYMENT SELESAI TANPA INTERVENSI MANUAL!"
echo "============================================================"
