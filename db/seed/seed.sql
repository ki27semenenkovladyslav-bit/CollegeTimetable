-- =====================================================================
-- Наповнення БД даними. Запуск (усередині контейнера):
--   psql -d timetable -v scale=small -f /db/seed/seed.sql
-- або з хоста: .\scripts\db-rebuild.ps1 -Scale small|large
-- =====================================================================
\set ON_ERROR_STOP on
SET client_min_messages = warning;

\echo '  - reference data'
\ir 10_reference.sql
\echo '  - name dictionaries'
\ir 20_dictionaries.sql
\echo '  - curriculum templates'
\ir 30_curriculum_templates.sql
\echo '  - generator procedures'
\ir 40_generator.sql

\echo '  - generating data, scale =' :scale
SET client_min_messages = notice;
CALL seed.generate(:'scale');
SET client_min_messages = warning;

\echo '  - VACUUM (ANALYZE)'
VACUUM (ANALYZE);

\pset pager off
\echo ''
\echo 'Обсяг даних:'
SELECT tbl AS "Таблиця", to_char(cnt, 'FM9 999 999 999') AS "Рядків"
FROM (
    SELECT 'lesson_occurrence'   AS tbl, count(*) AS cnt FROM lesson_occurrence   UNION ALL
    SELECT 'schedule_slot',              count(*)        FROM schedule_slot       UNION ALL
    SELECT 'workload_assignment',        count(*)        FROM workload_assignment UNION ALL
    SELECT 'curriculum_item',            count(*)        FROM curriculum_item     UNION ALL
    SELECT 'study_group',                count(*)        FROM study_group         UNION ALL
    SELECT 'teacher',                    count(*)        FROM teacher             UNION ALL
    SELECT 'classroom',                  count(*)        FROM classroom           UNION ALL
    SELECT 'discipline',                 count(*)        FROM discipline          UNION ALL
    SELECT 'semester',                   count(*)        FROM semester
) AS x
ORDER BY cnt DESC;

SELECT pg_size_pretty(pg_database_size(current_database())) AS "Розмір БД";
