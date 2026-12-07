#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

error_handler() {
    local line_no=$1
    local last_command=$2
    echo "[CRITICAL ERROR] (03_configure_sec.sh) Perintah '$last_command' gagal di baris $line_no!" >&2
    exit 1
}
trap 'error_handler ${LINENO} "$BASH_COMMAND"' ERR
trap 'echo "[INFO] Skrip dibatalkan oleh pengguna."; exit 130' INT TERM

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

echo "[STEP 3/3] Mengonfigurasi Database, Backend Service, SELinux/Firewall, & Nginx Proxy..."

# 1. Validasi variabel wajib dari environment
: "${APP_PORT:?Variabel APP_PORT wajib didefinisikan!}"
: "${DOMAIN_NAME:?Variabel DOMAIN_NAME wajib didefinisikan!}"
: "${DB_NAME:?Variabel DB_NAME wajib didefinisikan!}"
: "${DB_USER:?Variabel DB_USER wajib didefinisikan!}"
: "${DB_PASS:?Variabel DB_PASS wajib didefinisikan!}"

# 2. Pasang konfigurasi isolasi MariaDB (127.0.0.1) sesuai distro
if [ -d /etc/my.cnf.d ]; then
    sudo install -m 0644 "$PROJECT_ROOT/configs/database.cnf" /etc/my.cnf.d/99-webapp-hardening.cnf
elif [ -d /etc/mysql/mariadb.conf.d ]; then
    sudo install -m 0644 "$PROJECT_ROOT/configs/database.cnf" /etc/mysql/mariadb.conf.d/99-webapp-hardening.cnf
fi

sudo systemctl enable --now mariadb
sudo systemctl restart mariadb

# 3. Provisioning database dan user secara idempoten
sudo mariadb <<SQL
CREATE DATABASE IF NOT EXISTS \`${DB_NAME}\`;
CREATE USER IF NOT EXISTS '${DB_USER}'@'127.0.0.1' IDENTIFIED BY '${DB_PASS}';
CREATE USER IF NOT EXISTS '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
ALTER USER '${DB_USER}'@'127.0.0.1' IDENTIFIED BY '${DB_PASS}';
ALTER USER '${DB_USER}'@'localhost' IDENTIFIED BY '${DB_PASS}';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'127.0.0.1';
GRANT ALL PRIVILEGES ON \`${DB_NAME}\`.* TO '${DB_USER}'@'localhost';
FLUSH PRIVILEGES;
SQL

# 4. Deploy file environment rahasia berizin ketat (0600) & kode aplikasi backend
sudo install -o root -g webapp -m 0640 "$PROJECT_ROOT/.env" /etc/webapp/webapp.env
sudo install -o webapp -g webapp -m 0750 "$PROJECT_ROOT/app/app.py" /var/www/webapp/app.py

# 5. Deploy Custom Systemd Unit & aktifkan service
sudo install -m 0644 "$PROJECT_ROOT/systemd/webapp.service" /etc/systemd/system/webapp.service
if command -v restorecon >/dev/null 2>&1; then
    sudo restorecon -v /etc/systemd/system/webapp.service /var/www/webapp/app.py >/dev/null
fi
sudo systemctl daemon-reload
sudo systemctl enable --now webapp.service
sudo systemctl restart webapp.service

# 6. Pastikan nginx.conf bersih dari blok server bawaan yang bentrok di port 80
if [ -f /etc/redhat-release ]; then
    sudo tee /etc/nginx/nginx.conf > /dev/null << 'NGINX_MAIN'
user nginx;
worker_processes auto;
error_log /var/log/nginx/error.log notice;
pid /run/nginx.pid;
include /usr/share/nginx/modules/*.conf;

events {
    worker_connections 1024;
}

http {
    log_format main '$remote_addr - $remote_user [$time_local] "$request" '
                    '$status $body_bytes_sent "$http_referer" '
                    '"$http_user_agent" "$http_x_forwarded_for"';
    access_log /var/log/nginx/access.log main;
    sendfile on;
    tcp_nopush on;
    keepalive_timeout 65;
    include /etc/nginx/mime.types;
    default_type application/octet-stream;
    include /etc/nginx/conf.d/*.conf;
}
NGINX_MAIN
    sudo rm -f /etc/nginx/conf.d/uk4-app.conf
elif [ -d /etc/nginx/sites-enabled ]; then
    sudo rm -f /etc/nginx/sites-enabled/default
fi

# 7. Render template Nginx dinamis via envsubst (Slide 10 & 17)
# shellcheck disable=SC2016
envsubst '${APP_PORT} ${DOMAIN_NAME}' < "$PROJECT_ROOT/configs/nginx.conf" | sudo tee /etc/nginx/conf.d/webapp.conf > /dev/null
sudo nginx -t

# 8. Konfigurasi SELinux boolean (agar Nginx diizinkan proxy ke 127.0.0.1:8000) & Firewalld
if command -v getenforce >/dev/null 2>&1 && [ "$(getenforce)" != "Disabled" ]; then
    sudo setsebool -P httpd_can_network_connect on
fi

if systemctl is-active --quiet firewalld; then
    sudo firewall-cmd --permanent --zone=public --add-service=http >/dev/null
    sudo firewall-cmd --reload >/dev/null
fi

sudo systemctl enable --now nginx
sudo systemctl restart nginx

echo "[OK] Seluruh layanan Multi-Tier aktif dan terkonfigurasi."
