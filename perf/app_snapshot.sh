#!/usr/bin/env bash
# =====================================================================
# Статистика запитів вебзастосунку з pg_stat_statements (кеш планів, Max Auto Prepare).
# Запуск усередині контейнера (з хоста: docker compose exec -T db bash /perf/app_snapshot.sh …):
#   app_snapshot.sh reset                    — обнулити pg_stat_statements перед прогоном
#   app_snapshot.sh save <мітка>             — зберегти поточну статистику ролей tt_* у perf.statement_snapshot
#   app_snapshot.sh compare <мітка А> <мітка Б> — markdown-порівняння двох знімків (у stdout)
# Прогін навантаження — scripts/app-workload.ps1 (з хоста, проти запущеного застосунку).
# =====================================================================
set -euo pipefail

DB="${DB:-timetable}"
PERF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PSQL=(psql -X -q -v ON_ERROR_STOP=1 -U "${POSTGRES_USER:-postgres}" -d "$DB")

case "${1:-}" in
  reset)
    "${PSQL[@]}" -At -c "SELECT ext.pg_stat_statements_reset()" > /dev/null
    echo ">>> pg_stat_statements reset"
    ;;
  save)
    label="${2:?label required}"
    "${PSQL[@]}" -f "$PERF/lib/perf_schema.sql"
    "${PSQL[@]}" -v label="$label" <<'SQL'
DELETE FROM perf.statement_snapshot WHERE label = :'label';
INSERT INTO perf.statement_snapshot (label, queryid, role, query, calls, plans, total_plan_ms, total_exec_ms, rows)
SELECT :'label', s.queryid, r.rolname, s.query, s.calls, s.plans,
       round(s.total_plan_time::numeric, 3), round(s.total_exec_time::numeric, 3), s.rows
FROM ext.pg_stat_statements s
JOIN pg_roles r ON r.oid = s.userid
WHERE s.dbid = (SELECT oid FROM pg_database WHERE datname = current_database())
  AND r.rolname IN ('tt_viewer', 'tt_student', 'tt_teacher', 'tt_dispatcher', 'tt_admin');
SQL
    # змінні psql підставляються лише у вхідний потік, не в -c
    "${PSQL[@]}" -At -v label="$label" <<'SQL'
SELECT format('>>> saved %s: %s statements, %s calls, %s plans, plan %s ms, exec %s ms',
              :'label', count(*), sum(calls), sum(plans), round(sum(total_plan_ms)), round(sum(total_exec_ms)))
FROM perf.statement_snapshot WHERE label = :'label';
SQL
    ;;
  compare)
    a="${2:?label A required}"; b="${3:?label B required}"
    "${PSQL[@]}" -At -v a="$a" -v b="$b" <<'SQL'
WITH t AS (
    SELECT label, sum(calls) AS calls, sum(plans) AS plans,
           sum(total_plan_ms) AS plan_ms, sum(total_exec_ms) AS exec_ms
    FROM perf.statement_snapshot WHERE label IN (:'a', :'b') GROUP BY label
)
SELECT E'| Режим | Викликів | Планувань | Частка планувань | Планування, мс | Виконання, мс | Разом, мс |\n'
    || E'|---|---:|---:|---:|---:|---:|---:|\n'
    || string_agg(format('| %s | %s | %s | %s %% | %s | %s | %s |', label, calls, plans,
                         round(100.0 * plans / nullif(calls, 0), 1), round(plan_ms, 1), round(exec_ms, 1),
                         round(plan_ms + exec_ms, 1)),
                  E'\n' ORDER BY label = :'b', label)
FROM t;

\echo ''
SELECT E'| Запит (початок) | Роль | Викликів А / Б | Планувань А / Б | Сер. планування А → Б, мс | Сер. виконання А → Б, мс |\n'
    || E'|---|---|---:|---:|---:|---:|\n'
    || string_agg(row, E'\n' ORDER BY ord DESC)
FROM (
    SELECT coalesce(a.total_plan_ms + a.total_exec_ms, 0) AS ord,
           format('| `%s` | %s | %s / %s | %s / %s | %s → %s | %s → %s |',
                  left(regexp_replace(coalesce(a.query, b.query), '\s+', ' ', 'g'), 70),
                  coalesce(a.role, b.role),
                  coalesce(a.calls, 0), coalesce(b.calls, 0), coalesce(a.plans, 0), coalesce(b.plans, 0),
                  round(a.total_plan_ms / nullif(a.calls, 0), 3), round(b.total_plan_ms / nullif(b.calls, 0), 3),
                  round(a.total_exec_ms / nullif(a.calls, 0), 3), round(b.total_exec_ms / nullif(b.calls, 0), 3)) AS row
    FROM (SELECT * FROM perf.statement_snapshot WHERE label = :'a') a
    FULL JOIN (SELECT * FROM perf.statement_snapshot WHERE label = :'b') b
           ON b.queryid = a.queryid AND b.role = a.role
    ORDER BY ord DESC
    LIMIT 12
) x;
SQL
    ;;
  *)
    echo "usage: app_snapshot.sh reset | save <label> | compare <labelA> <labelB>" >&2
    exit 2
    ;;
esac
