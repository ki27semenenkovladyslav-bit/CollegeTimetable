-- =====================================================================
-- Ролі рівня кластера (спільні для всіх БД кластера). Скрипт ідемпотентний.
-- Виконується з БД postgres; паролі передаються змінними psql:
--   :app_password, :readonly_password
--
-- Групові ролі (NOLOGIN) — п'ять ролей застосунку за принципом найменших привілеїв:
--   tt_owner      — власник усіх об'єктів схем timetable / seed (DDL)
--   tt_viewer     — публічний перегляд: розклад, журнал занять (без приміток), довідники
--                   без персональних і фінансових даних викладачів (лише SELECT)
--   tt_student    — tt_viewer: розклад своєї групи, дисципліни й викладачі групи (лише SELECT)
--   tt_teacher    — tt_viewer + власне навантаження (представлення v_my_*) і статус
--                   ВЛАСНИХ занять у журналі (UPDATE (status) + політика RLS)
--   tt_dispatcher — tt_viewer + читання всіх даних; план, навантаження, розклад, журнал (заміни)
--   tt_admin      — tt_dispatcher + довідники, політика навантаження, користувачі застосунку,
--                   результати лабораторії perf
-- Ієрархія: tt_viewer ⊂ tt_student, tt_teacher, tt_dispatcher;  tt_dispatcher ⊂ tt_admin.
-- Логін-ролі:
--   tt_app        — підключення вебзастосунку: член усіх п'яти ролей, на кожну транзакцію
--                   вмикає роль користувача (SET LOCAL ROLE tt_<роль>)
--   tt_readonly   — аналітика / MCP-сервер: читання + статистика (pg_read_all_stats)
-- =====================================================================

SET client_min_messages = warning;

DO $$
DECLARE
    r text;
BEGIN
    FOREACH r IN ARRAY ARRAY['tt_owner', 'tt_viewer', 'tt_student', 'tt_teacher', 'tt_dispatcher', 'tt_admin',
                          'tt_app', 'tt_readonly'] LOOP
        IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN
            EXECUTE format('CREATE ROLE %I NOLOGIN', r);
        END IF;
    END LOOP;
END $$;

-- Ієрархія групових ролей
GRANT tt_viewer     TO tt_student, tt_teacher, tt_dispatcher;
GRANT tt_dispatcher TO tt_admin;

-- Логін-ролі
ALTER ROLE tt_app      LOGIN PASSWORD :'app_password';
ALTER ROLE tt_readonly LOGIN PASSWORD :'readonly_password';
GRANT tt_viewer, tt_student, tt_teacher, tt_dispatcher, tt_admin TO tt_app;
GRANT tt_viewer TO tt_readonly;
GRANT pg_read_all_stats TO tt_readonly;

-- Захисні налаштування read-only ролі: навіть помилковий DML не пройде,
-- а важкий аналітичний запит не триматиме з'єднання довше хвилини.
ALTER ROLE tt_readonly SET default_transaction_read_only = on;
ALTER ROLE tt_readonly SET statement_timeout = '60s';
ALTER ROLE tt_app      SET idle_in_transaction_session_timeout = '5min';

COMMENT ON ROLE tt_owner      IS 'Власник об''єктів схеми timetable (DDL)';
COMMENT ON ROLE tt_viewer     IS 'Переглядач: публічний розклад і довідники без персональних і фінансових даних (SELECT)';
COMMENT ON ROLE tt_student    IS 'Студент: розклад своєї групи, дисципліни й викладачі групи (SELECT)';
COMMENT ON ROLE tt_teacher    IS 'Викладач: власний розклад і навантаження, статус власних занять у журналі (RLS)';
COMMENT ON ROLE tt_dispatcher IS 'Диспетчер: навчальний план, педнавантаження, розклад, журнал занять (заміни, скасування)';
COMMENT ON ROLE tt_admin      IS 'Адміністратор: усі дані, довідники, політика, користувачі застосунку';
COMMENT ON ROLE tt_app        IS 'Логін вебзастосунку CollegeTimetable';
COMMENT ON ROLE tt_readonly   IS 'Логін для аналітики та MCP (read-only)';
