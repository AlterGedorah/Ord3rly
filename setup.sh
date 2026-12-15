#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

REPO_URL="https://github.com/AlterGedorah/Ord3rly.git"
BRANCH="prototype"
APP_DIR="$HOME/Ord3rly"
HTDOCS_DIR="$PREFIX/share/apache2/default-site/htdocs"
HTTPD_CONF="$PREFIX/etc/apache2/httpd.conf"
PGDATA="$PREFIX/var/lib/postgresql"
DB_NAME="orderly"

echo "=== 1. Installing Termux packages ==="
pkg update -y && pkg upgrade -y
pkg install -y git apache2 php php-apache php-pgsql postgresql

echo "=== 2. Configuring Apache for PHP ==="
sed -i 's|^LoadModule mpm_worker_module|#LoadModule mpm_worker_module|' "$HTTPD_CONF"
sed -i 's|^LoadModule mpm_event_module|#LoadModule mpm_event_module|' "$HTTPD_CONF"
sed -i 's|^#LoadModule mpm_prefork_module|LoadModule mpm_prefork_module|' "$HTTPD_CONF"

grep -q "^ServerName 127.0.0.1:8080" "$HTTPD_CONF" || echo "ServerName 127.0.0.1:8080" >> "$HTTPD_CONF"
grep -q "LoadModule php_module" "$HTTPD_CONF" || echo "LoadModule php_module libexec/apache2/libphp.so" >> "$HTTPD_CONF"

if ! grep -q "SetHandler application/x-httpd-php" "$HTTPD_CONF"; then
  cat << 'EOF' >> "$HTTPD_CONF"

<FilesMatch \.php$>
    SetHandler application/x-httpd-php
</FilesMatch>
EOF
fi

apachectl configtest

echo "=== 3. Syncing Ord3rly ($BRANCH branch) ==="
if [ -d "$APP_DIR/.git" ]; then
  git -C "$APP_DIR" fetch origin "$BRANCH"
  git -C "$APP_DIR" checkout -B "$BRANCH" "origin/$BRANCH"
else
  git clone -b "$BRANCH" --single-branch "$REPO_URL" "$APP_DIR"
fi
ln -sfn "$APP_DIR" "$HTDOCS_DIR/Ord3rly"

[ -f "$APP_DIR/.env" ] && set -a && . "$APP_DIR/.env" && set +a
DB_PASS="${ORD3RLY_DB_PASS:-3205}"
DB_PASS_ESC="${DB_PASS//\'/\'\'}"

echo "=== 4. Initializing PostgreSQL ==="
mkdir -p "$PGDATA" "$PREFIX/var/log"
if [ ! -f "$PGDATA/PG_VERSION" ]; then
  initdb "$PGDATA"
fi

if ! pg_ctl -D "$PGDATA" status > /dev/null 2>&1; then
  pg_ctl -D "$PGDATA" -l "$PREFIX/var/log/postgresql.log" start
  sleep 2
fi

psql -v ON_ERROR_STOP=1 -d postgres -c "ALTER USER postgres WITH PASSWORD '$DB_PASS_ESC';"
psql -v ON_ERROR_STOP=1 -d postgres -tc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'" | grep -q 1 || createdb "$DB_NAME"

SCHEMA_FILE=$(find "$APP_DIR" -maxdepth 2 -name "ord3rly_schema.sql" | head -n 1)
if [ -n "$SCHEMA_FILE" ]; then
  echo "=== 5. Importing $SCHEMA_FILE and migrations into $DB_NAME ==="
  psql -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$SCHEMA_FILE"
  for mig in "$APP_DIR"/migrations/0[1-5]*.sql; do
    [ -f "$mig" ] && psql -v ON_ERROR_STOP=1 -d "$DB_NAME" -f "$mig"
  done
else
  echo "Note: ord3rly_schema.sql not found in $APP_DIR — import your SQL schema manually."
fi

echo "=== 6. Starting Apache ==="
apachectl -k restart || apachectl -k start

echo ""
echo "Setup complete! Open in your browser:"
echo "  Cashier POS: http://127.0.0.1:8080/Ord3rly/public/"
echo "  Admin Page:  http://127.0.0.1:8080/Ord3rly/public/admin.php"