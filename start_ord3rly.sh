#!/data/data/com.termux/files/usr/bin/bash
set -euo pipefail

PGDATA="$PREFIX/var/lib/postgresql"
PGLOG="$PREFIX/var/log/postgresql.log"

mkdir -p "$PREFIX/var/log"

if pg_ctl -D "$PGDATA" status > /dev/null 2>&1; then
  echo "[OK] PostgreSQL is already running."
else
  pg_ctl -D "$PGDATA" -l "$PGLOG" start
  echo "[OK] PostgreSQL started."
fi

if pgrep -x httpd > /dev/null 2>&1; then
  apachectl -k restart
  echo "[OK] Apache restarted."
else
  apachectl -k start
  echo "[OK] Apache started."
fi

echo "Ord3rly is ready at: http://127.0.0.1:8080/Ord3rly/public/"