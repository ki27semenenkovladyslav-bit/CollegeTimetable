-- =====================================================================
-- Схема perf: результати лабораторії оптимізації (ідемпотентно).
-- Плани зберігаються повністю (jsonb), метрики витягуються представленнями.
-- =====================================================================
SET client_min_messages = warning;

CREATE SCHEMA IF NOT EXISTS perf;
COMMENT ON SCHEMA perf IS 'Лабораторія оптимізації: результати EXPLAIN (ANALYZE, BUFFERS)';

CREATE TABLE IF NOT EXISTS perf.run (
    id           bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    started_at   timestamptz NOT NULL DEFAULT now(),
    label        text        NOT NULL,
    runs         integer     NOT NULL,
    settings     jsonb,
    data_volume  jsonb
);

CREATE TABLE IF NOT EXISTS perf.measurement (
    id          bigint  GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    run_id      bigint  NOT NULL REFERENCES perf.run ON DELETE CASCADE,
    query_code  text    NOT NULL,
    variant     text    NOT NULL,
    iteration   integer NOT NULL,
    cache       text    NOT NULL CHECK (cache IN ('cold', 'warm')),
    plan        jsonb   NOT NULL
);
CREATE INDEX IF NOT EXISTS ix_measurement_run ON perf.measurement (run_id, query_code, variant);

-- Об'єкти, створені варіантом (індекси, матеріалізовані представлення), та їхній розмір
CREATE TABLE IF NOT EXISTS perf.artifact (
    run_id       bigint NOT NULL REFERENCES perf.run ON DELETE CASCADE,
    query_code   text   NOT NULL,
    variant      text   NOT NULL,
    object_name  text   NOT NULL,
    size_bytes   bigint NOT NULL
);

-- Метрики з кореневого вузла плану (лічильники буферів у EXPLAIN — накопичувальні, з дочірніми вузлами)
CREATE OR REPLACE VIEW perf.v_measurement AS
SELECT m.id, m.run_id, m.query_code, m.variant, m.iteration, m.cache,
       (m.plan -> 0 ->> 'Execution Time')::numeric                AS exec_ms,
       (m.plan -> 0 ->> 'Planning Time')::numeric                 AS planning_ms,
       (m.plan -> 0 -> 'Plan' ->> 'Node Type')                    AS top_node,
       (m.plan -> 0 -> 'Plan' ->> 'Actual Rows')::numeric         AS actual_rows,
       (m.plan -> 0 -> 'Plan' ->> 'Shared Hit Blocks')::bigint    AS shared_hit,
       (m.plan -> 0 -> 'Plan' ->> 'Shared Read Blocks')::bigint   AS shared_read,
       (m.plan -> 0 -> 'Plan' ->> 'Temp Read Blocks')::bigint     AS temp_read,
       (m.plan -> 0 -> 'Plan' ->> 'Temp Written Blocks')::bigint  AS temp_written,
       m.plan
FROM perf.measurement m;

-- percentile_cont повертає double precision; numeric потрібен для round(x, n)
DROP VIEW IF EXISTS perf.v_summary;
CREATE VIEW perf.v_summary AS
SELECT run_id, query_code, variant,
       (percentile_cont(0.5) WITHIN GROUP (ORDER BY exec_ms) FILTER (WHERE cache = 'warm'))::numeric AS median_ms,
       min(exec_ms)      FILTER (WHERE cache = 'warm') AS min_ms,
       max(exec_ms)      FILTER (WHERE cache = 'warm') AS max_ms,
       max(exec_ms)      FILTER (WHERE cache = 'cold') AS cold_ms,
       (percentile_cont(0.5) WITHIN GROUP (ORDER BY planning_ms) FILTER (WHERE cache = 'warm'))::numeric AS planning_ms,
       max(shared_hit)   FILTER (WHERE cache = 'warm') AS shared_hit,
       max(shared_read)  FILTER (WHERE cache = 'cold') AS cold_shared_read,
       max(temp_written) FILTER (WHERE cache = 'warm') AS temp_written,
       max(actual_rows)  FILTER (WHERE cache = 'warm') AS actual_rows,
       max(top_node)                                   AS top_node
FROM perf.v_measurement
GROUP BY run_id, query_code, variant;

-- Зведення прогону у форматі Markdown (для пояснювальної записки)
CREATE OR REPLACE FUNCTION perf.report_md(p_run bigint) RETURNS text
LANGUAGE plpgsql AS $$
DECLARE
    r       perf.run;
    q       record;
    v       record;
    v_base  numeric;
    v_objs  text;
    v_out   text;
BEGIN
    SELECT * INTO r FROM perf.run WHERE id = p_run;
    v_out := format(E'# Лабораторія оптимізації — прогін %s\n\n', r.label)
          || format(E'- PostgreSQL %s; work_mem = %s; shared_buffers = %s; effective_cache_size = %s; '
                    'random_page_cost = %s; JIT = %s; max_parallel_workers_per_gather = %s; track_io_timing = %s\n',
                    r.settings ->> 'server_version', r.settings ->> 'work_mem', r.settings ->> 'shared_buffers',
                    r.settings ->> 'effective_cache_size', r.settings ->> 'random_page_cost', r.settings ->> 'jit',
                    r.settings ->> 'max_parallel_workers_per_gather', r.settings ->> 'track_io_timing')
          || format(E'- Обсяг даних: lesson_occurrence = %s, schedule_slot = %s, workload_assignment = %s, '
                    'teacher = %s, study_group = %s; розмір БД %s\n',
                    r.data_volume ->> 'lesson_occurrence', r.data_volume ->> 'schedule_slot',
                    r.data_volume ->> 'workload_assignment', r.data_volume ->> 'teacher',
                    r.data_volume ->> 'study_group', r.data_volume ->> 'db_size')
          || format(E'- Метод: для кожного варіанта 1 «холодний» запуск (після pg_buffercache_evict_all()) '
                    'і %s «теплих»; у таблиці — медіана теплих запусків (окремо — медіана часу планування; '
                    'прискорення — за часом виконання). Буфери — 8 КБ сторінки.\n\n', r.runs);

    FOR q IN SELECT DISTINCT query_code FROM perf.measurement WHERE run_id = p_run ORDER BY 1 LOOP
        v_out := v_out || format(E'## %s\n\n', q.query_code)
              || E'| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Планування, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об''єкти |\n'
              || E'|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|\n';
        v_base := NULL;
        FOR v IN SELECT * FROM perf.v_summary WHERE run_id = p_run AND query_code = q.query_code ORDER BY variant LOOP
            v_base := coalesce(v_base, v.median_ms);
            SELECT string_agg(a.object_name || ' (' || pg_size_pretty(a.size_bytes) || ')', ', ')
            INTO v_objs
            FROM perf.artifact a
            WHERE a.run_id = p_run AND a.query_code = q.query_code AND a.variant = v.variant;
            v_out := v_out || format(E'| %s | %s | %s–%s | %s | %s | ×%s | %s | %s | %s | %s | %s |\n',
                         v.variant,
                         round(v.median_ms, 2),
                         round(v.min_ms, 2), round(v.max_ms, 2),
                         round(v.cold_ms, 2),
                         round(v.planning_ms, 2),
                         round(v_base / nullif(v.median_ms, 0), 1),
                         v.shared_hit, v.cold_shared_read, v.temp_written,
                         v.top_node,
                         coalesce(v_objs, '—'));
        END LOOP;
        v_out := v_out || E'\n';
    END LOOP;
    RETURN v_out;
END;
$$;

-- Знімки pg_stat_statements для запитів вебзастосунку (ролі tt_*): порівняння режимів роботи
-- (наприклад, без і з автопідготовкою запитів). Заповнює perf/app_snapshot.sh save <мітка>.
CREATE TABLE IF NOT EXISTS perf.statement_snapshot (
    id             bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    label          text        NOT NULL,
    taken_at       timestamptz NOT NULL DEFAULT now(),
    queryid        bigint,
    role           text        NOT NULL,
    query          text        NOT NULL,
    calls          bigint      NOT NULL,
    plans          bigint      NOT NULL,
    total_plan_ms  numeric     NOT NULL,
    total_exec_ms  numeric     NOT NULL,
    rows           bigint      NOT NULL
);
COMMENT ON TABLE perf.statement_snapshot IS 'Знімки pg_stat_statements для запитів застосунку (calls / plans / час планування й виконання)';

-- Результати лабораторії — лише адміністратору (сторінка «Аналіз запитів») і аналітиці (MCP)
REVOKE ALL ON ALL TABLES IN SCHEMA perf FROM tt_viewer;
REVOKE ALL ON SCHEMA perf FROM tt_viewer;
GRANT USAGE ON SCHEMA perf TO tt_admin, tt_readonly;
GRANT SELECT ON ALL TABLES IN SCHEMA perf TO tt_admin, tt_readonly;
