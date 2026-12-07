#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

error_handler() {
    local line_no=$1
    local last_command=$2
    echo "[CRITICAL ERROR] (01_setup_users.sh) Perintah '$last_command' gagal di baris $line_no!" >&2
    exit 1
}
trap 'error_handler ${LINENO} "$BASH_COMMAND"' ERR
trap 'echo "[INFO] Skrip dibatalkan oleh pengguna."; exit 130' INT TERM

echo "[STEP 1/3] Menyiapkan dedicated system user & direktori kerja idempoten..."

# 1. Buat group sistem webapp jika belum ada
getent group webapp >/dev/null || sudo groupadd -r webapp

# 2. Buat user sistem webapp tanpa shell interaktif (/sbin/nologin) jika belum ada
if ! id -u webapp >/dev/null 2>&1; then
    sudo useradd -r -g webapp -s /sbin/nologin -d /var/www/webapp -m -c "Web Application Daemon" webapp
    echo "[SUCCESS] User sistem 'webapp' berhasil dibuat."
else
    echo "[INFO] User sistem 'webapp' sudah tersedia (idempoten)."
fi

# 3. Buat direktori kerja, data, log, dan secret aplikasi secara idempoten
[ -d /var/www/webapp/data ] || sudo mkdir -p /var/www/webapp/data
[ -d /var/log/webapp ] || sudo mkdir -p /var/log/webapp
[ -d /etc/webapp ] || sudo mkdir -p /etc/webapp

# 4. Terapkan kepemilikan dan permission ketat 0750
sudo chown -R webapp:webapp /var/www/webapp /var/log/webapp
sudo chmod 0750 /var/www/webapp /var/www/webapp/data /var/log/webapp
sudo chmod 0750 /etc/webapp

echo "[OK] Provisioning user dan direktori selesai."
