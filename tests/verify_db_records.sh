#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

ENV_FILE="/etc/webapp/webapp.env"
DB_NAME="$(sudo awk -F= '/^DB_NAME=/{print $2}' "$ENV_FILE")"

RESULT="$(sudo mariadb -N -e "SELECT SCHEMA_NAME FROM INFORMATION_SCHEMA.SCHEMATA WHERE SCHEMA_NAME='${DB_NAME}';")"
if [ "$RESULT" = "$DB_NAME" ]; then
    echo "[DB VERIFIED] Skema database '$DB_NAME' aktif dan konsisten."
    exit 0
else
    echo "[DB ERROR] Skema database '$DB_NAME' tidak ditemukan!" >&2
    exit 1
fi
