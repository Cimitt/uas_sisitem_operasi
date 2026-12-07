#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

if [ "$(id -u)" -ne 0 ]; then
    exec sudo "$0" "$@"
fi

BASELINE="/var/log/sys_baseline.sha256"

if [ ! -f "$BASELINE" ]; then
    logger -p auth.alert "[SECURITY ALERT] Baseline FIM ($BASELINE) hilang atau belum diinisialisasi!"
    echo "[SECURITY ALERT] Baseline FIM ($BASELINE) hilang!" >&2
    exit 1
fi

if ! sha256sum -c "$BASELINE" --status 2>/dev/null; then
    logger -p auth.alert "[SECURITY ALERT] Perubahan file konfigurasi ilegal terdeteksi!"
    echo "[SECURITY ALERT] Perubahan file konfigurasi ilegal terdeteksi!" >&2
    sha256sum -c "$BASELINE" || true
    exit 1
fi

echo "[FIM OK] Seluruh hash SHA-256 file konfigurasi kritis valid."
exit 0
