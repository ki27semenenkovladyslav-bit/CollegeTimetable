-- =====================================================================
-- Запуск усіх тестів бізнес-правил (у порожній БД зі зібраною схемою).
--   bash /db/scripts/test.sh   або   .\scripts\db-test.ps1
-- =====================================================================
\set ON_ERROR_STOP on
SET client_min_messages = error;

\echo '  - framework'
\ir 00_framework.sql
\echo '  - reference data'
\ir ../seed/10_reference.sql
\echo '  - fixture'
\ir 10_fixture.sql
\echo '  - tests'
\ir 20_reference_tests.sql
\ir 30_planning_tests.sql
\ir 40_schedule_tests.sql
\ir 50_journal_tests.sql
\ir 60_security_tests.sql
\ir 70_app_tests.sql
\ir 80_roles_tests.sql
\ir 85_people_tests.sql
\ir 90_concurrency_tests.sql

\pset pager off
\pset format aligned
\echo ''
SELECT row_number() OVER (ORDER BY id) AS "№",
       suite                            AS "Набір",
       name                             AS "Тест",
       CASE WHEN ok THEN 'PASS' ELSE 'FAIL' END AS "Рез.",
       left(detail, 140)                AS "Деталі (код помилки [правило]: повідомлення)"
FROM test.result
ORDER BY id;

SELECT count(*)                       AS "Усього",
       count(*) FILTER (WHERE ok)     AS "Пройдено",
       count(*) FILTER (WHERE NOT ok) AS "Провалено"
FROM test.result;

DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM test.result WHERE NOT ok) THEN
        RAISE EXCEPTION 'Є непройдені тести: %', (SELECT count(*) FROM test.result WHERE NOT ok);
    END IF;
END $$;
