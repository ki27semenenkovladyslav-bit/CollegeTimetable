-- =====================================================================
-- 80. Права доступу (виконується суперкористувачем після створення об'єктів).
-- Принцип найменших привілеїв — п'ять ролей застосунку:
--   tt_viewer     — SELECT лише публічних даних: розклад, журнал (без приміток),
--                   довідники; викладачі — лише ПІБ і комісія (без ставок і дат)
--   tt_student    — = tt_viewer (лише SELECT; група — через fn_app_group_id())
--   tt_teacher    — tt_viewer + власні представлення v_my_* + UPDATE (status) журналу,
--                   рядки обмежує політика RLS: лише власні заняття, лише «проведено» / «скасовано»
--   tt_dispatcher — SELECT усього (крім облікових записів) + DML плану, навантаження, розкладу, журналу
--   tt_admin      — tt_dispatcher + DML довідників, політики; облікові записи через колонкові права
--                   і SECURITY DEFINER-функції; результати лабораторії perf
--   tt_readonly   — аналітика / MCP: SELECT усього, крім облікових записів
-- =====================================================================

GRANT USAGE ON SCHEMA timetable TO tt_viewer, tt_readonly;

-- ---------------------------------------------------------------------
-- 1. Публічне читання (tt_viewer; успадковують студент, викладач, диспетчер)
-- ---------------------------------------------------------------------
GRANT SELECT ON
    timetable.room_type,
    timetable.lesson_type,
    timetable.lesson_type_room_type,
    timetable.pair_slot,
    timetable.academic_year,
    timetable.semester,
    timetable.study_week,
    timetable.cycle_commission,
    timetable.specialty,
    timetable.study_group,
    timetable.subgroup,
    timetable.discipline,
    timetable.classroom,
    timetable.schedule_slot,
    timetable.v_group_year,
    timetable.v_semester_teaching_weeks,
    timetable.v_timetable,
    timetable.v_lesson,
    timetable.v_group_discipline
TO tt_viewer;

-- Колонкові права: ПІБ і комісія — публічні; ставка, посада, категорія, дати роботи — ні
GRANT SELECT (id, last_name, first_name, patronymic, full_name, short_name, commission_id)
    ON timetable.teacher TO tt_viewer;
-- Фото викладачів — довідник обличь для всіх, хто увійшов
GRANT SELECT ON timetable.teacher_photo TO tt_viewer;
-- Контакти викладачів: пошту й кабінет бачать студенти й викладачі, телефон — лише колеги-викладачі
-- (навчальна частина читає все). Публічний перегляд (tt_viewer) контактів не бачить.
GRANT SELECT (email, office_id) ON timetable.teacher TO tt_student;
GRANT SELECT (email, phone, office_id) ON timetable.teacher TO tt_teacher;
-- Студенти: ПІБ і підгрупа — студентам своєї групи й викладачам, які в ній ведуть заняття
-- (рядки обмежує RLS, див. розділ 9); залікова книжка, дата народження й контакти — лише
-- навчальній частині (власні — через v_my_student).
GRANT SELECT (id, group_id, subgroup_no, last_name, first_name, patronymic, full_name, short_name)
    ON timetable.student TO tt_student, tt_teacher;
GRANT SELECT ON timetable.student_photo TO tt_student, tt_teacher;
GRANT SELECT ON timetable.v_my_student TO tt_student;
-- Журнал занять: статус і заміни — публічні; примітки диспетчера й причини скасувань — ні
-- (причину скасування публічні ролі бачать лише через v_lesson)
GRANT SELECT (id, slot_id, lesson_date, status, substitute_teacher_id)
    ON timetable.lesson_occurrence TO tt_viewer;

-- ---------------------------------------------------------------------
-- 2. Викладач: лише «свої» представлення і статус власних занять
-- ---------------------------------------------------------------------
GRANT SELECT ON timetable.v_my_load, timetable.v_my_workload TO tt_teacher;
-- статус і причина скасування власних занять (рядки обмежує політика RLS нижче)
GRANT UPDATE (status, cancel_reason) ON timetable.lesson_occurrence TO tt_teacher;

-- ---------------------------------------------------------------------
-- 3. Диспетчер: читання всього + оперативні дані
-- ---------------------------------------------------------------------
GRANT SELECT ON ALL TABLES IN SCHEMA timetable TO tt_dispatcher;
GRANT INSERT, UPDATE, DELETE ON
    timetable.curriculum_item,
    timetable.workload_assignment,
    timetable.schedule_slot,
    timetable.lesson_occurrence
TO tt_dispatcher;

-- ---------------------------------------------------------------------
-- 4. Адміністратор: довідники, календар, групи, аудиторний фонд, політика
-- ---------------------------------------------------------------------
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
    timetable.pair_slot,
    timetable.student,
    timetable.teacher_photo,
    timetable.student_photo
TO tt_admin;
GRANT UPDATE ON timetable.policy TO tt_admin;

-- ---------------------------------------------------------------------
-- 5. Аналітика / MCP (tt_readonly): читання всього; облікові записи — див. нижче
-- ---------------------------------------------------------------------
GRANT SELECT ON ALL TABLES IN SCHEMA timetable TO tt_readonly;

-- Журнал змін пишуть лише тригери (SECURITY DEFINER від імені tt_owner)
REVOKE INSERT, UPDATE, DELETE, TRUNCATE ON timetable.change_log FROM tt_viewer, tt_dispatcher, tt_admin;

-- ---------------------------------------------------------------------
-- 6. Користувачі застосунку: хеш пароля не читає ЖОДНА роль (колонкові права).
-- Адміністратор бачить список без хешів і змінює роль, прив'язку, ім'я та активність
-- напряму (UPDATE лише цих колонок; правила — CHECK і тригери), а паролі — лише через
-- SECURITY DEFINER-функції, що самі обчислюють bcrypt.
-- ---------------------------------------------------------------------
REVOKE ALL ON timetable.app_user FROM tt_viewer, tt_student, tt_teacher, tt_dispatcher, tt_admin, tt_readonly;
GRANT SELECT (id, login, display_name, role, teacher_id, group_id, is_active, created_at, last_login_at)
    ON timetable.app_user TO tt_admin;
GRANT UPDATE (display_name, role, teacher_id, group_id, is_active) ON timetable.app_user TO tt_admin;

-- ---------------------------------------------------------------------
-- 7. Функції: за замовчуванням EXECUTE має PUBLIC — звужуємо до ролей застосунку.
-- Функції SECURITY INVOKER, тож запис даних (fn_generate_*) усе одно вимагає прав на таблиці.
-- ---------------------------------------------------------------------
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA timetable FROM PUBLIC;
GRANT  EXECUTE ON ALL FUNCTIONS IN SCHEMA timetable TO tt_viewer;

-- Керування обліковими записами — лише адміністратор
REVOKE EXECUTE ON FUNCTION
    timetable.fn_app_create_user(text, text, timetable.app_role, text, integer, integer),
    timetable.fn_app_upsert_user(text, text, timetable.app_role, text, integer, integer, integer),
    timetable.fn_app_set_password(integer, text)
FROM tt_viewer;
GRANT EXECUTE ON FUNCTION
    timetable.fn_app_create_user(text, text, timetable.app_role, text, integer, integer),
    timetable.fn_app_upsert_user(text, text, timetable.app_role, text, integer, integer, integer),
    timetable.fn_app_set_password(integer, text)
TO tt_admin;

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

-- ---------------------------------------------------------------------
-- 8. Row-level security журналу занять. Власник таблиці (tt_owner: тригери SECURITY DEFINER,
-- представлення) і суперкористувач (генератор, тести) політики обходять — RLS діє на ролі застосунку.
--   • читання — усім, хто має право SELECT (колонки обмежено вище);
--   • диспетчер і адміністратор — усі рядки;
--   • викладач — UPDATE лише ВЛАСНИХ занять (слот розкладу з його teacher_id), окрім уже
--     переданих на заміну, не старших за policy.journal_edit_days днів (журнал за давніший період
--     «закрито»), і лише на «проведено» / «скасовано».
-- Порушення WITH CHECK → 42501 «new row violates row-level security policy»;
-- чуже заняття для викладача просто «не існує» (UPDATE 0 рядків).
-- ---------------------------------------------------------------------
ALTER TABLE timetable.lesson_occurrence ENABLE ROW LEVEL SECURITY;

CREATE POLICY p_occurrence_read ON timetable.lesson_occurrence
    FOR SELECT
    USING (true);

CREATE POLICY p_occurrence_staff ON timetable.lesson_occurrence
    FOR ALL TO tt_dispatcher
    USING (true)
    WITH CHECK (true);

CREATE POLICY p_occurrence_teacher_own ON timetable.lesson_occurrence
    FOR UPDATE TO tt_teacher
    USING (status <> 'replaced'
           AND lesson_date >= coalesce((SELECT timetable.fn_journal_edit_from()), '-infinity'::date)
           AND EXISTS (SELECT 1 FROM timetable.schedule_slot s
                       WHERE s.id = slot_id AND s.teacher_id = (SELECT timetable.fn_app_teacher_id())))
    WITH CHECK (status IN ('conducted', 'cancelled')
                AND substitute_teacher_id IS NULL
                AND EXISTS (SELECT 1 FROM timetable.schedule_slot s
                            WHERE s.id = slot_id AND s.teacher_id = (SELECT timetable.fn_app_teacher_id())));

-- ---------------------------------------------------------------------
-- 9. Row-level security контингенту: студент бачить лише свою групу, викладач — групи, у яких
-- веде заняття (fn_app_teacher_groups), навчальна частина й аналітика — усіх. Фото студентів
-- підпорядковані тим самим правилам через EXISTS по student (RLS діє й усередині підзапиту).
-- ---------------------------------------------------------------------
ALTER TABLE timetable.student ENABLE ROW LEVEL SECURITY;

CREATE POLICY p_student_staff ON timetable.student
    FOR ALL TO tt_dispatcher, tt_readonly
    USING (true)
    WITH CHECK (true);

CREATE POLICY p_student_classmates ON timetable.student
    FOR SELECT TO tt_student
    USING (group_id = (SELECT timetable.fn_app_group_id()));

CREATE POLICY p_student_taught ON timetable.student
    FOR SELECT TO tt_teacher
    USING (group_id IN (SELECT timetable.fn_app_teacher_groups()));

ALTER TABLE timetable.student_photo ENABLE ROW LEVEL SECURITY;

CREATE POLICY p_student_photo_staff ON timetable.student_photo
    FOR ALL TO tt_dispatcher, tt_readonly
    USING (true)
    WITH CHECK (true);

CREATE POLICY p_student_photo_visible ON timetable.student_photo
    FOR SELECT TO tt_student, tt_teacher
    USING (EXISTS (SELECT 1 FROM timetable.student s WHERE s.id = student_id));

-- Генератор даних недоступний ролям застосунку
REVOKE ALL ON SCHEMA seed FROM PUBLIC;

-- Права на об'єкти, які tt_owner створить у майбутньому (міграції): нові таблиці не стають
-- публічними автоматично — до tt_viewer їх додають явно.
ALTER DEFAULT PRIVILEGES FOR ROLE tt_owner IN SCHEMA timetable GRANT SELECT ON TABLES TO tt_dispatcher, tt_readonly;
ALTER DEFAULT PRIVILEGES FOR ROLE tt_owner IN SCHEMA timetable REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
ALTER DEFAULT PRIVILEGES FOR ROLE tt_owner IN SCHEMA timetable GRANT EXECUTE ON FUNCTIONS TO tt_viewer;
