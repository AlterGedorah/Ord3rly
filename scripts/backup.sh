#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

[ -f .env ] && set -a && . ./.env && set +a

DB_HOST="${PGHOST:-127.0.0.1}"
DB_PORT="${PGPORT:-5432}"
DB_NAME="${ORD3RLY_DB_NAME:-orderly}"
DB_USER="${PGUSER:-postgres}"
export PGPASSWORD="${ORD3RLY_DB_PASS:-}"
BACKUP_DIR="${BACKUP_DIR:-$HOME/ord3rly_backups}"

mkdir -p "$BACKUP_DIR"

backup() {
  local out="$BACKUP_DIR/${DB_NAME}_$(date +%Y%m%d_%H%M%S).sql"
  pg_dump -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" --clean --if-exists -f "$out"
  echo "$out"
}

list_backups() {
  # shortcut: lists top-level .sql files newest-first; upgrade if subdirectories/retention are added
  ls -1t "$BACKUP_DIR"/*.sql 2>/dev/null || true
}

restore() {
  local file="${1:-}"
  local base
  base="$(basename "$file")"
  local target="$BACKUP_DIR/$base"
  [ -n "$file" ] && [ "$base" = "$file" ] && [ -f "$target" ] || { echo "Invalid backup file"; exit 1; }
  psql -v ON_ERROR_STOP=1 -h "$DB_HOST" -p "$DB_PORT" -U "$DB_USER" -d "$DB_NAME" -f "$target"
}

case "${1:-}" in
  backup)  backup ;;
  list)    list_backups ;;
  restore) restore "${2:-}" ;;
  *)       echo "Usage: $0 {backup|list|restore <file.sql>}"; exit 1 ;;
esac