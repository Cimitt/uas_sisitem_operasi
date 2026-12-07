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

echo "[STEP 3/3] Mengonfigurasi CIS Hardening, Isolasi DB, Firewalld, Nginx, Logrotate, & FIM..."

: "${APP_PORT:?Variabel APP_PORT wajib didefinisikan!}"
: "${DOMAIN_NAME:?Variabel DOMAIN_NAME wajib didefinisikan!}"
: "${DB_NAME:?Variabel DB_NAME wajib didefinisikan!}"
: "${DB_USER:?Variabel DB_USER wajib didefinisikan!}"
: "${DB_PASS:?Variabel DB_PASS wajib didefinisikan!}"

echo "[SEC] Menerapkan CIS Level 1 OS Hardening (Disable legacy services & tighten permissions)..."
LEGACY_UNITS=(telnet.socket rsh.socket rexec.socket tftp.socket avahi-daemon.service avahi-daemon.socket cockpit.socket cockpit.service)
for unit in "${LEGACY_UNITS[@]}"; do
    if systemctl list-unit-files "$unit" >/dev/null 2>&1; then
        sudo systemctl disable --now "$unit" >/dev/null 2>&1 || true
    fi
done

sudo chmod 0600 /etc/shadow /etc/gshadow
sudo chmod 0644 /etc/passwd /etc/group
sudo chmod 0440 /etc/sudoers

SYS_ACCOUNTS=(bin daemon adm lp sync shutdown halt mail operator games ftp)
for acct in "${SYS_ACCOUNTS[@]}"; do
    if id "$acct" >/dev/null 2>&1; then
        sudo usermod -L "$acct" >/dev/null 2>&1 || true
        if [ "$acct" != "sync" ] && [ "$acct" != "shutdown" ] && [ "$acct" != "halt" ]; then
            sudo usermod -s /sbin/nologin "$acct" >/dev/null 2>&1 || true
        fi
    fi
done

if [ -d /etc/my.cnf.d ]; then
    sudo install -m 0644 "$PROJECT_ROOT/configs/database.cnf" /etc/my.cnf.d/99-webapp-hardening.cnf
elif [ -d /etc/mysql/mariadb.conf.d ]; then
    sudo install -m 0644 "$PROJECT_ROOT/configs/database.cnf" /etc/mysql/mariadb.conf.d/99-webapp-hardening.cnf
fi

sudo systemctl enable --now mariadb
sudo systemctl restart mariadb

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

sudo install -o root -g webapp -m 0640 "$PROJECT_ROOT/.env" /etc/webapp/webapp.env
sudo install -o webapp -g webapp -m 0750 "$PROJECT_ROOT/app/app.py" /var/www/webapp/app.py

sudo install -m 0644 "$PROJECT_ROOT/systemd/webapp.service" /etc/systemd/system/webapp.service
if command -v restorecon >/dev/null 2>&1; then
    sudo restorecon -v /etc/systemd/system/webapp.service /var/www/webapp/app.py >/dev/null
fi
sudo systemctl daemon-reload
sudo systemctl enable --now webapp.service
sudo systemctl restart webapp.service

if [ -f /etc/redhat-release ]; then
    sudo tee /etc/nginx/nginx.conf > /dev/null << 'NGINX_MAIN'
user nginx;
worker_processes auto;
error_log /var/log/nginx/error.log notice;
pid /run/nginx.pid;
include /usr/share/nginx/modules/*.conf;

events {
    worker_connections 2048;
}

http {
    server_tokens off;
    log_format main '$remote_addr - $remote_user [$time_local] "$request" '
                    '$status $body_bytes_sent "$http_referer" '
                    '"$http_user_agent" "$http_x_forwarded_for"';
    access_log /var/log/nginx/access.log main;
    sendfile on;
    tcp_nopush on;
    tcp_nodelay on;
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

# shellcheck disable=SC2016
envsubst '${APP_PORT} ${DOMAIN_NAME}' < "$PROJECT_ROOT/configs/nginx.conf" | sudo tee /etc/nginx/conf.d/webapp.conf > /dev/null
sudo nginx -t

if command -v getenforce >/dev/null 2>&1 && [ "$(getenforce)" != "Disabled" ]; then
    sudo setsebool -P httpd_can_network_connect on
fi

if systemctl is-active --quiet firewalld; then
    echo "[SEC] Mengunci Firewalld zona public: hanya mengizinkan layanan ssh (22) & http (80)..."
    sudo firewall-cmd --permanent --zone=public --add-service=ssh >/dev/null
    sudo firewall-cmd --permanent --zone=public --add-service=http >/dev/null

    while IFS= read -r svc; do
        [ -z "$svc" ] && continue
        if [ "$svc" != "ssh" ] && [ "$svc" != "http" ]; then
            sudo firewall-cmd --permanent --zone=public --remove-service="$svc" >/dev/null || true
        fi
    done < <(sudo firewall-cmd --permanent --zone=public --list-services | tr ' ' '\n')

    while IFS= read -r prt; do
        [ -z "$prt" ] && continue
        sudo firewall-cmd --permanent --zone=public --remove-port="$prt" >/dev/null || true
    done < <(sudo firewall-cmd --permanent --zone=public --list-ports | tr ' ' '\n')

    while IFS= read -r rule; do
        [ -z "$rule" ] && continue
        sudo firewall-cmd --permanent --zone=public --remove-rich-rule="$rule" >/dev/null || true
    done < <(sudo firewall-cmd --permanent --zone=public --list-rich-rules)

    sudo firewall-cmd --reload >/dev/null
fi

sudo systemctl enable --now nginx
sudo systemctl restart nginx

sudo install -m 0644 "$PROJECT_ROOT/configs/logrotate-stack.conf" /etc/logrotate.d/stack

echo "[SEC] Membangun baseline SHA-256 FIM & menjadwalkan cron check_integrity.sh..."
sudo install -o root -g root -m 0750 "$PROJECT_ROOT/scripts/check_integrity.sh" /usr/local/bin/check_integrity.sh
if command -v restorecon >/dev/null 2>&1; then
    sudo restorecon -v /usr/local/bin/check_integrity.sh >/dev/null
fi

sudo sha256sum /etc/passwd /etc/shadow /etc/ssh/sshd_config /etc/nginx/nginx.conf /etc/nginx/conf.d/webapp.conf /etc/systemd/system/webapp.service | sudo tee /var/log/sys_baseline.sha256 >/dev/null
sudo chmod 0600 /var/log/sys_baseline.sha256

sudo tee /etc/cron.d/fim-check > /dev/null << 'CRON_FIM'
SHELL=/bin/bash
PATH=/sbin:/bin:/usr/sbin:/usr/bin:/usr/local/bin
*/5 * * * * root /usr/local/bin/check_integrity.sh >/dev/null 2>&1
CRON_FIM
sudo chmod 0644 /etc/cron.d/fim-check

if systemctl list-unit-files crond.service >/dev/null 2>&1; then
    sudo systemctl enable --now crond.service >/dev/null 2>&1 || true
elif systemctl list-unit-files cron.service >/dev/null 2>&1; then
    sudo systemctl enable --now cron.service >/dev/null 2>&1 || true
fi

echo "[OK] Seluruh layanan Multi-Tier, CIS Hardening, Logrotate, & FIM aktif!"
