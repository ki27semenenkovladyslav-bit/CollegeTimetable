-- =====================================================================
-- 80. Права доступу (виконується суперкористувачем після створення об'єктів)
--   tt_viewer     — SELECT на все
--   tt_dispatcher — + DML на план, навантаження, розклад, журнал занять
--   tt_admin      — + DML на довідники, календар, групи; UPDATE політики
-- =====================================================================

GRANT USAGE ON SCHEMA timetable TO tt_viewer;

-- Читання (таблиці й представлення)
GRANT SELECT ON ALL TABLES IN SCHEMA timetable TO tt_viewer;

-- Диспетчер: оперативні дані
GRANT INSERT, UPDATE, DELETE ON
    timetable.curriculum_item,
    timetable.workload_assignment,
    timetable.schedule_slot,
    timetable.lesson_occurrence
TO tt_dispatcher;

-- Адміністратор: довідники, календар, групи, аудиторний фонд
GRANT INSERT, UPDATE, DELETE ON
    timetable.room_type,
    timetable.lesson_type,
    timetable.lesson_type_room_type,
    timetable.cycle_commission,
    timetable.staff_position,
    timetable.teacher,
    timetable.specialty,
    timetable.study_group,
    timetable.subgroup,
    timetable.discipline,
    timetable.classroom,
    timetable.academic_year,
    timetable.semester,
    timetable.study_week,
    timetable.pair_slot
TO tt_admin;
GRANT UPDATE ON timetable.policy TO tt_admin;

-- Журнал змін пишуть лише тригери (SECURITY DEFINER від імені tt_owner)
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON timetable.change_log FROM tt_viewer, tt_dispatcher, tt_admin;

-- Функції: за замовчуванням EXECUTE має PUBLIC — звужуємо до ролей застосунку.
-- Функції SECURITY INVOKER, тож запис даних (fn_generate_*) усе одно вимагає прав на таблиці.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA timetable FROM PUBLIC;
GRANT  EXECUTE ON ALL FUNCTIONS IN SCHEMA timetable TO tt_viewer;

-- Особливість PostgreSQL: конструктори range-типу time_range (і його multirange) належать
-- суперкористувачу, а не власнику типу. Після REVOKE … FROM PUBLIC їх не зміг би викликати
-- навіть tt_owner — а ANALYZE/VACUUM виконується від імені власника таблиці й обчислює
-- вираз індексу ex_pair_slot_overlap. Повертаємо конструкторам стандартне право EXECUTE.
GRANT EXECUTE ON FUNCTION
    timetable.time_range(time, time),
    timetable.time_range(time, time, text),
    timetable.time_multirange(),
    timetable.time_multirange(timetable.time_range),
    timetable.time_multirange(timetable.time_range[])
TO PUBLIC;

-- Користувачі застосунку: хеш пароля не читає ЖОДНА роль застосунку (колонкові права);
-- адміністратор бачить список без хешів, а створює/змінює паролі лише через fn_app_upsert_user.
REVOKE ALL ON timetable.app_user FROM tt_viewer, tt_dispatcher, tt_admin;
GRANT SELECT (id, login, display_name, role, is_active, created_at, last_login_at) ON timetable.app_user TO tt_admin;
GRANT UPDATE (display_name, role, is_active) ON timetable.app_user TO tt_admin;
REVOKE EXECUTE ON FUNCTION timetable.fn_app_upsert_user(text, text, timetable.app_role, text) FROM tt_viewer;
GRANT  EXECUTE ON FUNCTION timetable.fn_app_upsert_user(text, text, timetable.app_role, text) TO tt_admin;

-- Генератор даних недоступний ролям застосунку
REVOKE ALL ON SCHEMA seed FROM PUBLIC;

-- Права на об'єкти, які tt_owner створить у майбутньому (міграції)
ALTER DEFAULT PRIVILEGES FOR ROLE tt_owner IN SCHEMA timetable GRANT SELECT ON TABLES TO tt_viewer;
ALTER DEFAULT PRIVILEGES FOR ROLE tt_owner IN SCHEMA timetable REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE tt_owner IN SCHEMA timetable GRANT EXECUTE ON FUNCTIONS TO tt_viewer;
