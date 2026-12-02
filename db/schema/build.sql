-- =====================================================================
-- Збирання схеми БД (виконується в цільовій базі від імені суперкористувача).
--   psql -d timetable -f /db/schema/build.sql
-- Усі об'єкти предметної області створюються від імені ролі tt_owner.
-- =====================================================================
\set ON_ERROR_STOP on
SET client_min_messages = warning;

\echo '  - 10 extensions & schemas'
\ir 10_extensions.sql

SET ROLE tt_owner;
SET search_path = timetable, ext, public;

\echo '  - 20 reference tables'
\ir 20_reference.sql
\echo '  - 30 planning tables'
\ir 30_planning.sql
\echo '  - 40 schedule tables'
\ir 40_schedule.sql
\echo '  - 50 functions'
\ir 50_functions.sql
\echo '  - 60 triggers'
\ir 60_triggers.sql
\echo '  - 70 views'
\ir 70_views.sql
\echo '  - 75 web app support'
\ir 75_app.sql

RESET ROLE;

\echo '  - 80 security'
\ir 80_security.sql

ANALYZE;
