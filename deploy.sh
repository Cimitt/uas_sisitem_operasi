#!/usr/bin/env bash
# Master Clean-Slate Idempotent Installer - UK5 v1.0.0-final
set -euo pipefail
IFS=$'\n\t'

TMP_DEPLOY_DIR="$(mktemp -d /tmp/uk5_deploy.XXXXXX)"

cleanup_temp() {
    if [ -d "$TMP_DEPLOY_DIR" ]; then
        rm -rf "$TMP_DEPLOY_DIR"
    fi
}

error_handler() {
    local line_no=$1
    local last_command=$2
    echo "[CRITICAL ERROR] (deploy.sh) Perintah '$last_command' gagal di baris $line_no!" >&2
    echo "[ROLLBACK] Membersihkan berkas sementara di $TMP_DEPLOY_DIR..." >&2
    cleanup_temp
    exit 1
}
trap 'error_handler ${LINENO} "$BASH_COMMAND"' ERR
trap 'cleanup_temp' EXIT
trap 'echo "[INFO] Deployment dibatalkan."; cleanup_temp; exit 130' INT TERM

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ENV_FILE="$PROJECT_ROOT/.env"
DEPLOY_ENV="production"

for arg in "$@"; do
    case "$arg" in
        --env=*) DEPLOY_ENV="${arg#*=}" ;;
    esac
done

echo "============================================================"
echo " ZERO-TOUCH DEPLOYMENT MULTI-TIER (MODE: $DEPLOY_ENV)"
echo "============================================================"

if [ ! -f "$ENV_FILE" ]; then
    if [ -f "$PROJECT_ROOT/.env.example" ]; then
        cp "$PROJECT_ROOT/.env.example" "$ENV_FILE"
    elif [ -f "$PROJECT_ROOT/env.example" ]; then
        cp "$PROJECT_ROOT/env.example" "$ENV_FILE"
    else
        echo "[ERROR] Template .env.example tidak ditemukan!" >&2
        exit 1
    fi
    echo "[INFO] Clean-slate terdeteksi: menginisialisasi .env otomatis dari template."
fi

chmod 0600 "$ENV_FILE"
set -a
# shellcheck source=/dev/null
source "$ENV_FILE"
set +a

: "${APP_PORT:?Variabel APP_PORT wajib didefinisikan!}"
: "${DOMAIN_NAME:?Variabel DOMAIN_NAME wajib didefinisikan!}"
: "${DB_NAME:?Variabel DB_NAME wajib didefinisikan!}"
: "${DB_USER:?Variabel DB_USER wajib didefinisikan!}"
: "${DB_PASS:?Variabel DB_PASS wajib didefinisikan!}"

bash "$PROJECT_ROOT/scripts/01_setup_users.sh"
bash "$PROJECT_ROOT/scripts/02_install_deps.sh"
bash "$PROJECT_ROOT/scripts/03_configure_sec.sh"

echo "============================================================"
echo " [SUCCESS] CLEAN-SLATE DEPLOYMENT SELESAI (EXIT CODE 0)"
echo "============================================================"
