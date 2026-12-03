-- =====================================================================
-- Тести: ролі та права, аудит змін, представлення й функції
-- =====================================================================

-- Ролі (SET LOCAL ROLE діє до кінця транзакції; RESET ROLE — для успішних гілок)
CALL test.expect_error('Безпека', 'tt_viewer не може змінювати дані',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_viewer;
           INSERT INTO room_type (code, name) VALUES ('X_TEST', 'Тестове приміщення');
       END $d$$q$,
    '42501');

CALL test.expect_error('Безпека', 'tt_dispatcher не може змінювати довідник викладачів',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_dispatcher;
           UPDATE teacher SET rate = 1.00 WHERE id = test.id('T3');
       END $d$$q$,
    '42501');

CALL test.expect_ok('Безпека', 'tt_dispatcher розподіляє навантаження (тригер SECURITY DEFINER блокує рядок викладача)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_dispatcher;
           INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
           VALUES (test.id('CI_MATH_LEC'), test.id('T2'), 8);
           RESET ROLE;
       END $d$$q$);

CALL test.expect_error('Безпека', 'Журнал змін не можна підробити напряму',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_dispatcher;
           INSERT INTO change_log (table_name, operation, row_id) VALUES ('schedule_slot', 'DELETE', 1);
       END $d$$q$,
    '42501');

SELECT test.check('Безпека', 'tt_readonly: default_transaction_read_only = on і statement_timeout = 60s',
    EXISTS (SELECT 1
            FROM pg_db_role_setting s
            JOIN pg_roles r ON r.oid = s.setrole
            WHERE r.rolname = 'tt_readonly'
              AND 'default_transaction_read_only=on' = ANY (s.setconfig)
              AND 'statement_timeout=60s' = ANY (s.setconfig)));

CALL test.expect_error('Безпека', 'tt_readonly не має прав на зміну даних',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_readonly;
           DELETE FROM lesson_occurrence WHERE id = 1;
       END $d$$q$,
    '42501');

-- Аудит
SELECT test.check('Аудит', 'Statement-level тригер записав вставки навантаження в change_log',
    EXISTS (SELECT 1 FROM change_log WHERE table_name = 'workload_assignment' AND operation = 'INSERT'));

CALL test.expect_ok('Аудит', 'Зміна навантаження від імені користувача застосунку',
    $q$DO $d$ BEGIN
           PERFORM set_config('timetable.app_user', 'dispatcher@test', true);
           UPDATE workload_assignment SET hours = 10 WHERE id = test.id('W_EXAM');
       END $d$$q$);
SELECT test.check('Аудит', 'change_log фіксує користувача застосунку і старе/нове значення',
    EXISTS (SELECT 1 FROM change_log
            WHERE app_user = 'dispatcher@test' AND operation = 'UPDATE'
              AND (old_data ->> 'id')::int = test.id('W_EXAM')
              AND new_data ? 'teacher_id'));

-- Представлення та функції
SELECT test.check('Представлення', 'Шифр групи обчислюється для року: G1 у 2020/2021 = 1КІ1',
    (SELECT group_code = '1КІ1' AND course_no = 1 FROM v_group_year
     WHERE group_id = test.id('G1') AND academic_year_id = test.id('Y2020')));

SELECT test.check('Представлення', 'Покриття плану: лабораторну розподілено на обидві підгрупи і повністю поставлено в розклад',
    (SELECT assigned_hours = 64 AND unassigned_hours = 0 AND scheduled_hours = 64
     FROM v_curriculum_coverage WHERE curriculum_item_id = test.id('CI_DB_LAB')));

SELECT test.check('Представлення', 'fn_slot_hours і v_semester_week_hours узгоджені',
    (SELECT bool_and(h.hours = fn_slot_hours(h.semester_id, h.weeks)) FROM v_semester_week_hours h));

SELECT test.check('Представлення', 'fn_free_rooms не повертає зайняту аудиторію',
    NOT EXISTS (SELECT 1 FROM fn_free_rooms(DATE '2020-09-07', 1) WHERE classroom_id = test.id('R101')));

SELECT test.check('Представлення', 'fn_free_rooms повертає вільну аудиторію з потрібною місткістю',
    EXISTS (SELECT 1 FROM fn_free_rooms(DATE '2020-09-07', 1, 20) WHERE classroom_id = test.id('R102')));

SELECT test.check('Представлення', 'v_timetable: людиночитаний розклад',
    (SELECT day_name = 'Понеділок' AND group_code = '1КІ1' AND lesson_type_code = 'LEC' AND classroom = '1-101'
     FROM v_timetable WHERE slot_id = test.id('SL_DB_LEC')));

SELECT test.check('Представлення', 'Розширена статистика MCV (10 000 значень) для залежних колонок: семестр+група, статус+дата',
    (SELECT count(*) = 4 FROM pg_statistic_ext
     WHERE stxname IN ('st_ci_semester_group', 'st_wa_semester_group', 'st_slot_semester_group', 'st_occurrence_status_date')
       AND stxkind = '{m}' AND stxstattarget = 10000));
