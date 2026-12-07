#!/usr/bin/env bash
set -euo pipefail
IFS=$'\n\t'

PROJECT_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENV_FILE="/etc/webapp/webapp.env"
[ -f "$ENV_FILE" ] || ENV_FILE="$PROJECT_ROOT/.env"

# shellcheck source=/dev/null
sudo test -f "$ENV_FILE"
DB_NAME="$(sudo awk -F= '/^DB_NAME=/{print $2}' "$ENV_FILE")"
DB_PASS="$(sudo awk -F= '/^DB_PASS=/{print $2}' "$ENV_FILE")"

sudo mkdir -p /var/backups/db
sudo chmod 0700 /var/backups/db

DUMP_CMD="mysqldump"
command -v mariadb-dump >/dev/null 2>&1 && DUMP_CMD="mariadb-dump"

echo "[BACKUP] Mencadangkan & mengenkripsi database '$DB_NAME' dengan GPG AES256..."
sudo "$DUMP_CMD" --single-transaction "$DB_NAME" | sudo gpg --batch --yes --pinentry-mode loopback --cipher-algo AES256 --passphrase "$DB_PASS" -c -o /var/backups/db/mariadb_backup_latest.sql.gpg
sudo chmod 0600 /var/backups/db/mariadb_backup_latest.sql.gpg
echo "[OK] Backup terenkripsi tersimpan di /var/backups/db/mariadb_backup_latest.sql.gpg"
