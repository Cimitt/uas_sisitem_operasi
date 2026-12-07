#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

error_handler() {
    local line_no=$1
    local last_command=$2
    echo "[CRITICAL ERROR] (02_install_deps.sh) Perintah '$last_command' gagal di baris $line_no!" >&2
    exit 1
}
trap 'error_handler ${LINENO} "$BASH_COMMAND"' ERR
trap 'echo "[INFO] Skrip dibatalkan oleh pengguna."; exit 130' INT TERM

echo "[STEP 2/3] Mendeteksi distribusi OS & memasang paket secara non-interaktif..."

if [ -f /etc/os-release ]; then
    # shellcheck source=/dev/null
    . /etc/os-release
    OS_ID=$ID
else
    echo "[ERROR] File /etc/os-release tidak dikenali!" >&2
    exit 1
fi

case "$OS_ID" in
    rhel|rocky|almalinux|fedora)
        echo "[INFO] Terdeteksi RHEL family ($OS_ID). Menjalankan instalasi via dnf..."
        sudo dnf install -y nginx mariadb-server python3 python3-pip python3-pymysql gettext curl ShellCheck logrotate cronie iproute procps-ng
        ;;
    ubuntu|debian)
        echo "[INFO] Terdeteksi Debian/Ubuntu family ($OS_ID). Menjalankan instalasi via apt-get..."
        export DEBIAN_FRONTEND=noninteractive
        sudo apt-get update -y
        sudo apt-get install -y nginx mariadb-server python3 python3-pip python3-pymysql gettext-base curl shellcheck logrotate cron iproute2 procps
        ;;
    *)
        echo "[ERROR] Distro '$OS_ID' belum didukung!" >&2
        exit 1
        ;;
esac

echo "[OK] Instalasi seluruh dependensi paket selesai."
