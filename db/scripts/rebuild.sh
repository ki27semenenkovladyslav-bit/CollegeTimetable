#!/usr/bin/env bash
# Повна перебудова бази даних: ролі кластера -> нова БД -> схема -> (опційно) дані.
# Запуск усередині контейнера:  bash /db/scripts/rebuild.sh [small|large|none] [db_name]
# З хоста (PowerShell):          .\scripts\db-rebuild.ps1 -Scale small
set -euo pipefail

SCALE="${1:-small}"
DB="${2:-timetable}"
DB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

case "$SCALE" in
  small|large|none) ;;
  *) echo "Unknown scale '$SCALE' (expected: small | large | none)" >&2; exit 2 ;;
esac

: "${TT_APP_PASSWORD:?TT_APP_PASSWORD is not set}"
: "${TT_READONLY_PASSWORD:?TT_READONLY_PASSWORD is not set}"

PSQL=(psql -X -q -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}")
START=$(date +%s)

echo ">>> [1/4] Cluster roles"
"${PSQL[@]}" -d postgres \
  -v app_password="$TT_APP_PASSWORD" \
  -v readonly_password="$TT_READONLY_PASSWORD" \
  -f "$DB_DIR/schema/00_roles.sql"

echo ">>> [2/4] Database '$DB' (drop & create)"
"${PSQL[@]}" -d postgres -v db="$DB" -f "$DB_DIR/schema/01_database.sql"

echo ">>> [3/4] Schema"
"${PSQL[@]}" -d "$DB" -f "$DB_DIR/schema/build.sql"

if [[ -n "${TT_WEB_PASSWORD:-}" ]]; then
  echo ">>> Web app users (admin / dispatcher / viewer)"
  "${PSQL[@]}" -d "$DB" -v web_password="$TT_WEB_PASSWORD" -f "$DB_DIR/scripts/app_users.sql"
fi

if [[ "$SCALE" != "none" ]]; then
  echo ">>> [4/4] Seed data: $SCALE"
  "${PSQL[@]}" -d "$DB" -v scale="$SCALE" -f "$DB_DIR/seed/seed.sql"
else
  echo ">>> [4/4] Seed skipped"
fi

echo ">>> Done: database '$DB' rebuilt in $(( $(date +%s) - START )) s"
