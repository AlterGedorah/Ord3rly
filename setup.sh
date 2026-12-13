#!/data/data/com.termux/files/usr/bin/bash
set -e

REPO_URL="https://github.com/AlterGedorah/Ord3rly.git"
BRANCH="prototype"
APP_DIR="$HOME/Ord3rly"
HTDOCS_DIR="$PREFIX/share/apache2/default-site/htdocs"
HTTPD_CONF="$PREFIX/etc/apache2/httpd.conf"
PGDATA="$PREFIX/var/lib/postgresql"
DB_NAME="orderly"
DB_PASS="3205"

echo "=== 1. Installing Termux packages ==="
pkg update -y && pkg upgrade -y
pkg install -y git apache2 php php-apache php-pgsql postgresql

echo "=== 2. Configuring Apache for PHP ==="
# Ensure only mpm_prefork is active (required by libphp.so)
sed -i 's|^LoadModule mpm_worker_module|#LoadModule mpm_worker_module|' "$HTTPD_CONF"
sed -i 's|^LoadModule mpm_event_module|#LoadModule mpm_event_module|' "$HTTPD_CONF"
sed -i 's|^#LoadModule mpm_prefork_module|LoadModule mpm_prefork_module|' "$HTTPD_CONF"

# Add ServerName, php_module, and .php handler if not already present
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

echo "=== 3. Cloning Ord3rly ($BRANCH branch) ==="
rm -rf "$APP_DIR"
git clone -b "$BRANCH" --single-branch "$REPO_URL" "$APP_DIR"
ln -sfn "$APP_DIR" "$HTDOCS_DIR/Ord3rly"

echo "=== 4. Initializing PostgreSQL ==="
mkdir -p "$PGDATA" "$PREFIX/var/log"
if [ ! -f "$PGDATA/PG_VERSION" ]; then
  initdb "$PGDATA"
fi

if ! pg_ctl -D "$PGDATA" status > /dev/null 2>&1; then
  pg_ctl -D "$PGDATA" -l "$PREFIX/var/log/postgresql.log" start
  sleep 2
fi

psql -d postgres -c "ALTER USER postgres WITH PASSWORD '$DB_PASS';"
psql -d postgres -tc "SELECT 1 FROM pg_database WHERE datname = '$DB_NAME'" | grep -q 1 || createdb "$DB_NAME"

# Import schema if found in repository
SCHEMA_FILE=$(find "$APP_DIR" -maxdepth 2 -name "ord3rly_schema.sql" | head -n 1)
if [ -n "$SCHEMA_FILE" ]; then
  echo "=== 5. Importing $SCHEMA_FILE into $DB_NAME ==="
  psql -d "$DB_NAME" -f "$SCHEMA_FILE"
else
  echo "Note: ord3rly_schema.sql not found in $APP_DIR — import your SQL schema manually."
fi

echo "=== 6. Starting Apache ==="
apachectl -k restart || apachectl -k start

echo ""
echo "Setup complete! Open in your browser:"
echo "  Cashier POS: http://127.0.0.1:8080/Ord3rly/public/"
echo "  Admin Page:  http://127.0.0.1:8080/Ord3rly/public/admin.php"