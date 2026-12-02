#!/usr/bin/env bash
# Тести бізнес-правил БД на окремій тимчасовій базі timetable_test.
# Запуск усередині контейнера: bash /db/scripts/test.sh [--keep]
# З хоста (PowerShell):         .\scripts\db-test.ps1
set -euo pipefail

DB="timetable_test"
KEEP="${1:-}"
DB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PSQL=(psql -X -q -v ON_ERROR_STOP=1 --username "${POSTGRES_USER:-postgres}")

bash "$DB_DIR/scripts/rebuild.sh" none "$DB"

echo ">>> Running tests"
set +e
"${PSQL[@]}" -d "$DB" -f "$DB_DIR/tests/run_tests.sql"
STATUS=$?
set -e

if [[ "$KEEP" != "--keep" ]]; then
  "${PSQL[@]}" -d postgres -c "DROP DATABASE IF EXISTS $DB WITH (FORCE);"
fi

if [[ $STATUS -ne 0 ]]; then
  echo ">>> TESTS FAILED" >&2
  exit $STATUS
fi
echo ">>> ALL TESTS PASSED"
