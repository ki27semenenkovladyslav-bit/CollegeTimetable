-- =====================================================================
-- Схеми та розширення (виконується суперкористувачем).
-- =====================================================================

-- Розширення винесено в окрему схему ext, щоб не засмічувати public.
CREATE SCHEMA ext;
COMMENT ON SCHEMA ext IS 'Розширення PostgreSQL';

-- btree_gist: оператор "=" для скалярних типів у GiST-індексах (потрібен для EXCLUDE USING gist)
CREATE EXTENSION btree_gist SCHEMA ext;
-- pg_trgm: триграмний пошук за фрагментом рядка (лабораторія оптимізації)
CREATE EXTENSION pg_trgm SCHEMA ext;
-- pg_stat_statements: статистика виконання запитів (лабораторія оптимізації)
CREATE EXTENSION pg_stat_statements SCHEMA ext;
-- pgcrypto: bcrypt-хеші паролів користувачів застосунку (crypt / gen_salt)
CREATE EXTENSION pgcrypto SCHEMA ext;
-- pg_buffercache: стан буферного кешу; у PG 18 дозволяє примусово витіснити сторінки ("холодний" кеш)
CREATE EXTENSION pg_buffercache SCHEMA ext;

GRANT USAGE ON SCHEMA ext TO tt_owner, tt_viewer;

-- Предметна область
CREATE SCHEMA timetable AUTHORIZATION tt_owner;
COMMENT ON SCHEMA timetable IS 'Розклад занять і педагогічне навантаження викладачів коледжу';

-- Генератор тестових даних (не є частиною предметної області, доступ лише власнику)
CREATE SCHEMA seed AUTHORIZATION tt_owner;
COMMENT ON SCHEMA seed IS 'Генератор реалістичних тестових даних (small / large)';

REVOKE ALL ON SCHEMA public FROM PUBLIC;

ALTER DATABASE :"DBNAME" SET search_path = timetable, ext, public;
