#!/usr/bin/env bash
# =====================================================================
# Лабораторія оптимізації запитів: заміри EXPLAIN (ANALYZE, BUFFERS) до/після.
# Запуск усередині контейнера: bash /perf/run.sh        (з хоста: .\scripts\perf-run.ps1)
#   RUNS=5   — кількість "теплих" повторів кожного варіанта (у звіті — медіана)
#   ONLY=q2  — лише вказані запити: номер (q2) або назва каталогу; кілька — через кому (ONLY=q7,q8)
#
# perf/queries/<qN_назва>/
#   NN_slug.sql         — варіант запиту (лише SELECT; параметри — змінні psql з params.psql)
#   NN_slug.setup.psql  — (опц.) команди сесії перед EXPLAIN, напр. SET work_mem
#   NN_slug.up.sql      — (опц.) DDL перед замірами варіанта: індекси, матеріалізовані представлення
#   NN_slug.down.sql    — (опц.) відкат DDL після замірів (варіанти незалежні один від одного)
#
# Для кожного варіанта: 1 "холодний" прогін (після pg_buffercache_evict_all — PostgreSQL 18)
# + RUNS "теплих"; усі плани у FORMAT JSON зберігаються в perf.measurement, текстовий план —
# у results/<час>/<запит>/<варіант>.txt, зведення — results/<час>/summary.md і summary.csv.
# =====================================================================
set -euo pipefail

DB="${DB:-timetable}"
RUNS="${RUNS:-5}"
ONLY="${ONLY:-}"
PERF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
STAMP="$(date +%Y-%m-%d_%H%M%S)"
OUT="$PERF/results/$STAMP"
mkdir -p "$OUT"

PSQL=(psql -X -q -v ON_ERROR_STOP=1 -U "${POSTGRES_USER:-postgres}" -d "$DB")

echo ">>> Perf lab run $STAMP (warm runs per variant: $RUNS)"
"${PSQL[@]}" -f "$PERF/lib/perf_schema.sql"

# --- Параметри: статичні + обчислені один раз (межа сторінки для keyset-пагінації) ---
cp "$PERF/params.psql" "$OUT/params.psql"
{
  cat "$PERF/params.psql"
  cat <<'SQL'
SELECT lesson_date AS k_date, id AS k_id
FROM timetable.lesson_occurrence
ORDER BY lesson_date DESC, id DESC
OFFSET :page_offset - 1 LIMIT 1 \gset
\echo '\\set k_date' :'k_date'
\echo '\\set k_id' :k_id
SQL
} | "${PSQL[@]}" -At >> "$OUT/params.psql"

RUN_ID=$("${PSQL[@]}" -At -c "
    INSERT INTO perf.run (label, runs, settings, data_volume)
    SELECT '$STAMP', $RUNS,
           (SELECT jsonb_object_agg(name, current_setting(name))
            FROM pg_settings
            WHERE name IN ('server_version', 'work_mem', 'shared_buffers', 'effective_cache_size',
                           'random_page_cost', 'jit', 'max_parallel_workers_per_gather', 'track_io_timing')),
           jsonb_build_object(
               'lesson_occurrence',   (SELECT count(*) FROM timetable.lesson_occurrence),
               'schedule_slot',       (SELECT count(*) FROM timetable.schedule_slot),
               'workload_assignment', (SELECT count(*) FROM timetable.workload_assignment),
               'teacher',             (SELECT count(*) FROM timetable.teacher),
               'study_group',         (SELECT count(*) FROM timetable.study_group),
               'db_size',             pg_size_pretty(pg_database_size(current_database())))
    RETURNING id")

explain() {   # $1 — файл варіанта, $2 — файл setup (або порожньо), $3 — опції EXPLAIN
  { cat "$OUT/params.psql"; [[ -n "$2" ]] && cat "$2"; echo "EXPLAIN ($3)"; cat "$1"; } | "${PSQL[@]}" -At
}

store() {     # $1 запит, $2 варіант, $3 ітерація, $4 cold|warm, $5 план (JSON)
  # План — через stdin у dollar-quoting: JSON великого плану (десятки таблиць) перевищує
  # ліміт довжини одного аргументу командного рядка (psql -v plan=…).
  {
    echo "INSERT INTO perf.measurement (run_id, query_code, variant, iteration, cache, plan)"
    printf "VALUES (%s, '%s', '%s', %s, '%s', \$perfplan\$" "$RUN_ID" "$1" "$2" "$3" "$4"
    printf '%s' "$5"
    echo "\$perfplan\$::jsonb);"
  } | "${PSQL[@]}"
}

rel_sizes() { # індекси та матеріалізовані представлення: ім'я|розмір у байтах
  "${PSQL[@]}" -At -F '|' -c "
    SELECT c.oid::regclass, pg_relation_size(c.oid)
    FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname IN ('timetable', 'perf') AND c.relkind IN ('i', 'm')
    ORDER BY 1"
}

for qdir in "$PERF"/queries/*/; do
  q="$(basename "$qdir")"
  if [[ -n "$ONLY" ]]; then
    match=0
    IFS=',' read -ra prefixes <<< "$ONLY"
    # номер запиту (q1 — лише q1_…, не q10_…) або повна назва каталогу
    for prefix in "${prefixes[@]}"; do [[ "$q" == "$prefix" || "$q" == "${prefix}_"* ]] && match=1; done
    [[ $match -eq 0 ]] && continue
  fi
  echo ">>> $q"
  mkdir -p "$OUT/$q"

  for vfile in "$qdir"[0-9][0-9]_*.sql; do
    case "$vfile" in *.up.sql|*.down.sql) continue ;; esac
    v="$(basename "$vfile" .sql)"
    base="${vfile%.sql}"
    setup=""
    [[ -f "$base.setup.psql" ]] && setup="$base.setup.psql"

    if [[ -f "$base.up.sql" ]]; then
      before="$(rel_sizes)"
      "${PSQL[@]}" -f "$base.up.sql"
      after="$(rel_sizes)"
      comm -13 <(printf '%s\n' "$before" | cut -d'|' -f1 | sort) \
               <(printf '%s\n' "$after"  | cut -d'|' -f1 | sort) |
      while read -r rel; do
        [[ -z "$rel" ]] && continue
        size="$(printf '%s\n' "$after" | grep -F "$rel|" | head -1 | cut -d'|' -f2)"
        "${PSQL[@]}" -c "INSERT INTO perf.artifact (run_id, query_code, variant, object_name, size_bytes)
                         VALUES ($RUN_ID, '$q', '$v', '$rel', $size)"
      done
    fi

    # "Холодний" буферний кеш PostgreSQL (кеш ОС при цьому лишається теплим)
    "${PSQL[@]}" -At -c "SELECT ext.pg_buffercache_evict_all()" > /dev/null
    store "$q" "$v" 0 cold "$(explain "$vfile" "$setup" "ANALYZE, BUFFERS, SETTINGS, FORMAT JSON")"

    plan=""
    for i in $(seq 1 "$RUNS"); do
      plan="$(explain "$vfile" "$setup" "ANALYZE, BUFFERS, SETTINGS, FORMAT JSON")"
      store "$q" "$v" "$i" warm "$plan"
    done
    printf '%s\n' "$plan" > "$OUT/$q/$v.json"
    explain "$vfile" "$setup" "ANALYZE, BUFFERS, SETTINGS" > "$OUT/$q/$v.txt"

    [[ -f "$base.down.sql" ]] && "${PSQL[@]}" -f "$base.down.sql"

    "${PSQL[@]}" -At -c "
      SELECT format('    %-32s median %10s ms   cold %10s ms   %s',
                    variant, round(median_ms, 2), round(cold_ms, 2), top_node)
      FROM perf.v_summary WHERE run_id = $RUN_ID AND query_code = '$q' AND variant = '$v'"
  done
done

"${PSQL[@]}" -At -c "SELECT perf.report_md($RUN_ID)" > "$OUT/summary.md"
"${PSQL[@]}" -c "\copy (SELECT * FROM perf.v_summary WHERE run_id = $RUN_ID ORDER BY query_code, variant) TO '$OUT/summary.csv' WITH (FORMAT csv, HEADER)"
cp "$OUT/summary.md" "$PERF/results/LATEST.md"

echo ">>> Results: perf/results/$STAMP/summary.md (copy: perf/results/LATEST.md)"
