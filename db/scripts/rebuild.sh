#!/usr/bin/env bash
# Повна перебудова бази даних: ролі кластера -> нова БД -> схема -> (опційно) дані -> демо-користувачі.
# Результати лабораторії оптимізації (схема perf) переносяться в нову БД: заміри не втрачаються.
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

# Результати лабораторії (perf/run.sh) зберігаються в самій БД — переносимо їх у нову
KEEP_PERF=""
if [[ "$("${PSQL[@]}" -d postgres -Atc "SELECT 1 FROM pg_database WHERE datname = '$DB'")" == "1" ]]    && [[ "$("${PSQL[@]}" -d "$DB" -Atc "SELECT 1 FROM pg_namespace WHERE nspname = 'perf'")" == "1" ]]; then
  KEEP_PERF="$(mktemp /tmp/perf_keep.XXXXXX)"
  echo ">>> Saving optimization lab results (schema perf)"
  pg_dump --username "${POSTGRES_USER:-postgres}" --schema=perf -d "$DB" -f "$KEEP_PERF"
fi

echo ">>> [2/4] Database '$DB' (drop & create)"
"${PSQL[@]}" -d postgres -v db="$DB" -f "$DB_DIR/schema/01_database.sql"

echo ">>> [3/4] Schema"
"${PSQL[@]}" -d "$DB" -f "$DB_DIR/schema/build.sql"

if [[ "$SCALE" != "none" ]]; then
  echo ">>> [4/4] Seed data: $SCALE"
  "${PSQL[@]}" -d "$DB" -v scale="$SCALE" -f "$DB_DIR/seed/seed.sql"
else
  echo ">>> [4/4] Seed skipped"
fi

# Після даних: викладач і студент прив'язуються до реальних записів
if [[ -n "${TT_WEB_PASSWORD:-}" ]]; then
  echo ">>> Web app users (admin / dispatcher / teacher / student / viewer)"
  "${PSQL[@]}" -d "$DB" -v web_password="$TT_WEB_PASSWORD" -f "$DB_DIR/scripts/app_users.sql"
fi

if [[ -n "$KEEP_PERF" ]]; then
  echo ">>> Restoring optimization lab results (schema perf)"
  "${PSQL[@]}" -d "$DB" -f "$KEEP_PERF" > /dev/null
  "${PSQL[@]}" -d "$DB" -c "REVOKE ALL ON ALL TABLES IN SCHEMA perf FROM tt_viewer;
                             REVOKE ALL ON SCHEMA perf FROM tt_viewer;
                             GRANT USAGE ON SCHEMA perf TO tt_admin, tt_readonly;
                             GRANT SELECT ON ALL TABLES IN SCHEMA perf TO tt_admin, tt_readonly;"
  rm -f "$KEEP_PERF"
fi

echo ">>> Done: database '$DB' rebuilt in $(( $(date +%s) - START )) s"
