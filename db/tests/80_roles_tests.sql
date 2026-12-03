-- =====================================================================
-- Тести: п'ять ролей застосунку, прив'язка облікових записів до викладача / групи,
-- найменші привілеї (колонкові права), RLS журналу занять, правила облікових записів.
-- Ідентичність користувача — timetable.app_user (як у вебзастосунку).
-- Семестр 2020: SL_DB_LEC — заняття T1 (група G1) щопонеділка 1-ю парою; SL_T7 — заняття T7.
-- =====================================================================

SELECT test.check('Ролі', 'tt_app — член усіх п''яти ролей застосунку (SET LOCAL ROLE)',
    (SELECT bool_and(pg_has_role('tt_app', r, 'MEMBER'))
     FROM unnest(ARRAY['tt_viewer', 'tt_student', 'tt_teacher', 'tt_dispatcher', 'tt_admin']) AS r));

SELECT test.check('Ролі', 'Журнал занять захищено політиками RLS',
    (SELECT relrowsecurity FROM pg_class WHERE oid = 'lesson_occurrence'::regclass));

-- Облікові записи з прив'язкою
SELECT test.check('Ролі', 'Обліковий запис викладача прив''язано до викладача T1',
    (SELECT fn_app_create_user('test.teacher', NULL, 'teacher', 'Secret-123', test.id('T1'), NULL) > 0));

SELECT test.check('Ролі', 'Ім''я за замовчуванням — ПІБ викладача',
    (SELECT u.display_name = t.full_name FROM app_user u JOIN teacher t ON t.id = u.teacher_id
     WHERE u.login = 'test.teacher'));

SELECT test.check('Ролі', 'Обліковий запис студента прив''язано до групи G1',
    (SELECT fn_app_create_user('test.student', NULL, 'student', 'Secret-123', NULL, test.id('G1')) > 0));

SELECT test.check('Ролі', 'fn_app_login повертає роль і прив''язку викладача',
    (SELECT role = 'teacher' AND teacher_id = test.id('T1') AND group_id IS NULL
     FROM fn_app_login('test.teacher', 'Secret-123')));

CALL test.expect_error('Ролі', 'Роль teacher без викладача відхиляється',
    $q$SELECT fn_app_create_user('test.nobody', NULL, 'teacher', 'Secret-123')$q$,
    '23514', 'ck_app_user_binding');

CALL test.expect_error('Ролі', 'Роль student без групи відхиляється',
    $q$SELECT fn_app_create_user('test.nobody', NULL, 'student', 'Secret-123')$q$,
    '23514', 'ck_app_user_binding');

CALL test.expect_error('Ролі', 'Диспетчер не прив''язується до групи (інші ролі — без прив''язки)',
    $q$SELECT fn_app_create_user('test.nobody', 'Х', 'dispatcher', 'Secret-123', NULL, test.id('G1'))$q$,
    '23514', 'ck_app_user_binding');

CALL test.expect_error('Ролі', 'Один обліковий запис на викладача',
    $q$SELECT fn_app_create_user('test.teacher2', NULL, 'teacher', 'Secret-123', test.id('T1'))$q$,
    '23505', 'uq_app_user_teacher');

CALL test.expect_error('Ролі', 'Зайнятий логін не перезаписується (на відміну від upsert)',
    $q$SELECT fn_app_create_user('test.teacher', 'Х', 'viewer', 'Secret-123')$q$,
    '23505', 'uq_app_user_login');

SELECT test.check('Ролі', 'fn_app_teacher_id / fn_app_group_id: ідентичність береться з облікового запису',
    test.as_role('tt_teacher', 'test.teacher', $q$SELECT fn_app_teacher_id() = test.id('T1') AND fn_app_group_id() IS NULL$q$)
    AND test.as_role('tt_student', 'test.student', $q$SELECT fn_app_group_id() = test.id('G1') AND fn_app_teacher_id() IS NULL$q$));

-- Переглядач і студент: лише SELECT публічних даних
SELECT test.check('Ролі', 'tt_student читає заняття своєї групи (v_lesson)',
    test.as_role('tt_student', 'test.student', $q$SELECT count(*) > 0 FROM v_lesson WHERE group_id = fn_app_group_id()$q$));

SELECT test.check('Ролі', 'tt_student бачить дисципліни групи з викладачами (v_group_discipline, без годин)',
    test.as_role('tt_student', 'test.student',
        $q$SELECT count(*) > 0 FROM v_group_discipline WHERE group_id = fn_app_group_id()$q$));

CALL test.expect_error('Ролі', 'tt_student не бачить годин навантаження (workload_assignment)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_student;
           PERFORM hours FROM workload_assignment;
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'tt_student не бачить ставок викладачів (колонкові права teacher.rate)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_student;
           PERFORM rate FROM teacher;
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'tt_student не бачить норм викладачів (v_teacher_load)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_student;
           PERFORM * FROM v_teacher_load;
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'tt_student не змінює журнал занять',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_student;
           UPDATE lesson_occurrence SET status = 'cancelled' WHERE slot_id = test.id('SL_DB_LEC');
       END $d$$q$,
    '42501');

CALL test.expect_ok('Ролі', 'tt_viewer читає публічні ПІБ викладачів і розклад',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_viewer;
           PERFORM id, short_name, full_name, commission_id FROM teacher;
           PERFORM * FROM v_timetable;
           RESET ROLE;
       END $d$$q$);

CALL test.expect_error('Ролі', 'tt_viewer не читає примітки журналу (колонкові права)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_viewer;
           PERFORM note FROM lesson_occurrence;
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'tt_viewer не має доступу до «моїх» представлень викладача',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_viewer;
           PERFORM * FROM v_my_load;
       END $d$$q$,
    '42501');

-- Викладач: лише власне навантаження
SELECT test.check('Ролі', 'v_my_load: викладач бачить лише власне навантаження',
    test.as_role('tt_teacher', 'test.teacher',
        $q$SELECT count(*) > 0 AND bool_and(teacher_id = test.id('T1')) FROM v_my_load$q$));

SELECT test.check('Ролі', 'v_my_load узгоджено з v_teacher_load (норма, розподілено, у розкладі, проведено)',
    test.as_role('tt_dispatcher', 'test.teacher',
        $q$SELECT count(*) > 0
                  AND bool_and(m.norm_hours = l.norm_hours AND m.assigned_hours = l.assigned_hours
                               AND m.timetable_hours = l.timetable_hours AND m.conducted_hours = l.conducted_hours)
           FROM v_my_load m
           JOIN v_teacher_load l ON l.teacher_id = m.teacher_id AND l.academic_year_id = m.academic_year_id$q$));

SELECT test.check('Ролі', 'v_my_workload: лише закріплення поточного викладача',
    test.as_role('tt_dispatcher', 'test.teacher',
        $q$SELECT count(*) > 0 AND bool_and(w.teacher_id = test.id('T1'))
           FROM v_my_workload m JOIN workload_assignment w ON w.id = m.workload_id$q$));

SELECT test.check('Ролі', 'Без прив''язки «мої» представлення порожні (диспетчер)',
    test.as_role('tt_dispatcher', 'dispatcher@test', $q$SELECT NOT EXISTS (SELECT 1 FROM v_my_load)$q$));

CALL test.expect_error('Ролі', 'tt_teacher не бачить навантаження інших викладачів (workload_assignment)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_teacher;
           PERFORM * FROM workload_assignment;
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'tt_teacher не бачить v_teacher_load',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_teacher;
           PERFORM * FROM v_teacher_load;
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'tt_teacher не редагує сітку розкладу',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_teacher;
           DELETE FROM schedule_slot WHERE id = test.id('SL_DB_LEC');
       END $d$$q$,
    '42501');

-- Викладач: RLS журналу — лише власні заняття, лише «проведено» / «скасовано».
-- Фікстура — 2020 рік, тож для перевірки цих правил вікно журналу знімаємо (NULL = без обмеження);
-- саме вікно (policy.journal_edit_days) перевіряється окремо нижче.
CALL test.expect_ok('Ролі', 'Вікно журналу: без обмеження на час перевірок 2020 року',
    $q$UPDATE policy SET journal_edit_days = NULL$q$);

CALL test.expect_rows('Ролі', 'RLS: викладач позначає ВЛАСНЕ заняття проведеним',
    'tt_teacher', 'test.teacher',
    $q$UPDATE lesson_occurrence SET status = 'conducted'
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-14'$q$,
    1);

CALL test.expect_rows('Ролі', 'RLS: чуже заняття для викладача «не існує» (0 рядків)',
    'tt_teacher', 'test.teacher',
    $q$UPDATE lesson_occurrence SET status = 'cancelled'
       WHERE slot_id = test.id('SL_T7') AND lesson_date = DATE '2020-09-11'$q$,
    0);

CALL test.expect_error('Ролі', 'RLS WITH CHECK: викладач не повертає статус «заплановано»',
    $q$DO $d$ BEGIN
           PERFORM set_config('timetable.app_user', 'test.teacher', true);
           SET LOCAL ROLE tt_teacher;
           UPDATE lesson_occurrence SET status = 'planned'
           WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-14';
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'Викладач не призначає заміну (UPDATE лише колонки status)',
    $q$DO $d$ BEGIN
           PERFORM set_config('timetable.app_user', 'test.teacher', true);
           SET LOCAL ROLE tt_teacher;
           UPDATE lesson_occurrence SET status = 'replaced', substitute_teacher_id = test.id('T2')
           WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-28';
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'Викладач не пише примітки журналу',
    $q$DO $d$ BEGIN
           PERFORM set_config('timetable.app_user', 'test.teacher', true);
           SET LOCAL ROLE tt_teacher;
           UPDATE lesson_occurrence SET note = 'Хворів'
           WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-28';
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'Правила журналу діють і для викладача: майбутнє заняття не «проведене» (TT042)',
    $q$DO $d$ BEGIN
           PERFORM set_config('timetable.app_user', 'test.teacher', true);
           SET LOCAL ROLE tt_teacher;
           UPDATE lesson_occurrence SET status = 'conducted'
           WHERE slot_id = test.id('SL_G9')
             AND lesson_date = (SELECT max(lesson_date) FROM lesson_occurrence WHERE slot_id = test.id('SL_G9'));
       END $d$$q$,
    'TT042', 'rule_occurrence_not_future');

SELECT test.check('Ролі', 'Аудит: change_log фіксує, хто з викладачів позначив заняття',
    EXISTS (SELECT 1 FROM change_log
            WHERE table_name = 'lesson_occurrence' AND operation = 'UPDATE'
              AND app_user = 'test.teacher' AND new_data ->> 'status' = 'conducted'));

CALL test.expect_ok('Ролі', 'Блокування облікового запису викладача',
    $q$UPDATE app_user SET is_active = false WHERE login = 'test.teacher'$q$);

CALL test.expect_rows('Ролі', 'Заблокований викладач не змінює навіть власних занять',
    'tt_teacher', 'test.teacher',
    $q$UPDATE lesson_occurrence SET status = 'conducted'
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-10-05'$q$,
    0);

SELECT test.check('Ролі', 'fn_app_session не повертає заблокований запис (сесію буде завершено)',
    NOT EXISTS (SELECT 1 FROM fn_app_session('test.teacher')));

CALL test.expect_ok('Ролі', 'Розблокування',
    $q$UPDATE app_user SET is_active = true WHERE login = 'test.teacher'$q$);

-- Історія змін (v_change_log): людиночитаний опис і різниця версій
SELECT test.check('Історія', 'fn_jsonb_diff: лише змінені поля, «поле: було → стало»',
    fn_jsonb_diff('{"a": 1, "b": "x", "c": null}', '{"a": 1, "b": "y", "d": 2}') = 'b: x → y; d: ∅ → 2');

SELECT test.check('Історія', 'v_change_log: зміна статусу викладачем — хто, предмет і різниця',
    EXISTS (SELECT 1 FROM v_change_log
            WHERE app_user = 'test.teacher' AND table_title = 'Журнал занять' AND operation_name = 'змінено'
              AND subject LIKE '14.09.2020 · 1-а пара · 1КІ1 · %' AND details LIKE '%status: planned → conducted%'));

SELECT test.check('Історія', 'v_change_log: закріплення навантаження описано викладачем і дисципліною',
    EXISTS (SELECT 1 FROM v_change_log
            WHERE table_name = 'workload_assignment' AND operation = 'INSERT' AND subject LIKE '% · Математика · %'));

CALL test.expect_error('Історія', 'Історію змін не читають викладач і студент',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_teacher;
           PERFORM * FROM v_change_log;
       END $d$$q$,
    '42501');

-- Вікно журналу: викладач не змінює статус занять, старших за policy.journal_edit_days днів
CALL test.expect_ok('Ролі', 'Вікно журналу: 14 днів',
    $q$UPDATE policy SET journal_edit_days = 14$q$);

SELECT test.check('Ролі', 'fn_journal_edit_from() = сьогодні − 14 днів (викладач не читає policy, функція SECURITY DEFINER)',
    test.as_role('tt_teacher', 'test.teacher', $q$SELECT fn_journal_edit_from() = current_date - 14$q$));

CALL test.expect_rows('Ролі', 'Вікно журналу: власне заняття, старше за 14 днів, викладачеві не змінити (0 рядків)',
    'tt_teacher', 'test.teacher',
    $q$UPDATE lesson_occurrence SET status = 'cancelled'
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-10-12'$q$,
    0);

CALL test.expect_rows('Ролі', 'Вікно журналу: майбутнє власне заняття скасувати можна',
    'tt_teacher', 'test.teacher',
    $q$UPDATE lesson_occurrence SET status = 'cancelled'
       WHERE slot_id = test.id('SL_G9')
         AND lesson_date = (SELECT max(lesson_date) FROM lesson_occurrence WHERE slot_id = test.id('SL_G9'))$q$,
    1);

CALL test.expect_rows('Ролі', 'Вікно журналу не обмежує диспетчера',
    'tt_dispatcher', 'test.dispatcher',
    $q$UPDATE lesson_occurrence SET status = 'conducted'
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-10-12'$q$,
    1);

CALL test.expect_error('Ролі', 'Вікно журналу — від 0 до 365 днів (CHECK)',
    $q$UPDATE policy SET journal_edit_days = 400$q$,
    '23514', 'ck_policy_journal_days');

-- Диспетчер: усі рядки журналу; облікових записів не бачить
CALL test.expect_rows('Ролі', 'RLS: диспетчер скасовує будь-яке заняття',
    'tt_dispatcher', 'test.dispatcher',
    $q$UPDATE lesson_occurrence SET status = 'cancelled'
       WHERE slot_id = test.id('SL_T7') AND lesson_date = DATE '2020-09-11'$q$,
    1);

CALL test.expect_error('Ролі', 'tt_dispatcher не читає облікових записів',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_dispatcher;
           PERFORM login FROM app_user;
       END $d$$q$,
    '42501');

CALL test.expect_error('Ролі', 'tt_dispatcher не скидає паролі',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_dispatcher;
           PERFORM fn_app_set_password(1, 'whatever-123');
       END $d$$q$,
    '42501');

-- Заміни: кандидати узгоджені з правилом TT041
SELECT test.check('Ролі', 'fn_substitute_candidates: без викладача за розкладом і звільнених',
    (SELECT count(*) > 0 AND NOT bool_or(c.teacher_id IN (test.id('T1'), test.id('T6')))
     FROM fn_substitute_candidates((SELECT id FROM lesson_occurrence
                                    WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-21')) c));

CALL test.expect_ok('Ролі', 'Перший кандидат на заміну проходить перевірку тригера TT041',
    $q$UPDATE lesson_occurrence o
       SET status = 'replaced',
           substitute_teacher_id = (SELECT c.teacher_id FROM fn_substitute_candidates(o.id) c LIMIT 1)
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-21'$q$);

-- Адміністратор: колонкові права на облікові записи, паролі — лише через функції
CALL test.expect_error('Ролі', 'tt_admin не змінює хеш пароля напряму',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_admin;
           UPDATE app_user SET password_hash = '$2a$10$abc' WHERE login = 'test.student';
       END $d$$q$,
    '42501');

CALL test.expect_ok('Ролі', 'fn_app_set_password: скидання пароля адміністратором',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_admin;
           PERFORM fn_app_set_password((SELECT id FROM app_user WHERE login = 'test.student'), 'NewPass-456');
           RESET ROLE;
       END $d$$q$);

SELECT test.check('Ролі', 'Після скидання — вхід лише з новим паролем',
    EXISTS (SELECT 1 FROM fn_app_login('test.student', 'NewPass-456'))
    AND NOT EXISTS (SELECT 1 FROM fn_app_login('test.student', 'Secret-123')));

-- Втрата прив'язки: ON DELETE SET NULL + CHECK узгоджує тригер
DO $fx$
DECLARE
    v_id integer;
BEGIN
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on)
    SELECT 'Видаленко', 'Тарас', 'Іванович', commission_id, position_id, 1.00, DATE '2015-08-25'
    FROM teacher WHERE id = test.id('T1')
    RETURNING id INTO v_id;
    PERFORM test.put('T_DEL', v_id);
    PERFORM fn_app_create_user('test.orphan', NULL, 'teacher', 'Secret-123', v_id);
END $fx$;

CALL test.expect_ok('Ролі', 'Видалення викладача з обліковим записом (ON DELETE SET NULL)',
    $q$DELETE FROM teacher WHERE id = test.id('T_DEL')$q$);

SELECT test.check('Ролі', 'Запис без прив''язки став «переглядачем» і заблокований',
    (SELECT role = 'viewer' AND NOT is_active AND teacher_id IS NULL FROM app_user WHERE login = 'test.orphan'));

CALL test.expect_ok('Ролі', 'tt_admin змінює роль і прив''язку (колонкові права UPDATE)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_admin;
           UPDATE app_user SET role = 'student', group_id = test.id('G2'), is_active = true
           WHERE login = 'test.orphan';
           RESET ROLE;
       END $d$$q$);

-- Хоча б один активний адміністратор
SELECT test.check('Ролі', 'Другий резервний адміністратор',
    (SELECT fn_app_upsert_user('test.root2', 'Резервний адміністратор 2', 'admin', 'Secret-123') > 0));

CALL test.expect_ok('Ролі', 'Блокування одного з кількох адміністраторів дозволено',
    $q$UPDATE app_user SET is_active = false WHERE login = 'test.root2'$q$);

CALL test.expect_error('Ролі', 'Не можна заблокувати всіх адміністраторів',
    $q$UPDATE app_user SET is_active = false WHERE role = 'admin'$q$,
    'TT061', 'rule_last_admin');

CALL test.expect_error('Ролі', 'Не можна понизити роль останніх адміністраторів',
    $q$UPDATE app_user SET role = 'viewer' WHERE role = 'admin'$q$,
    'TT061', 'rule_last_admin');

CALL test.expect_error('Ролі', 'Не можна видалити всіх адміністраторів',
    $q$DELETE FROM app_user WHERE role = 'admin'$q$,
    'TT061', 'rule_last_admin');

-- Аудит облікових записів (change_log → «Історія змін»): без хешів паролів і без записів про входи
SELECT test.check('Аудит', 'Аудит: зміна ролі й прив''язки обліковим записом адміністратора',
    EXISTS (SELECT 1 FROM v_change_log
            WHERE table_name = 'app_user' AND operation = 'UPDATE' AND subject LIKE 'test.orphan · %'
              AND details LIKE '%role: viewer → student%'));

SELECT test.check('Аудит', 'Аудит: втрата прив''язки (ON DELETE SET NULL) — роль і блокування видно в історії',
    EXISTS (SELECT 1 FROM v_change_log
            WHERE table_name = 'app_user' AND subject LIKE 'test.orphan · %'
              AND details LIKE '%is_active: true → false%' AND details LIKE '%role: teacher → viewer%'));

SELECT test.check('Аудит', 'Аудит: скидання пароля — «змінено», без хеша',
    EXISTS (SELECT 1 FROM v_change_log
            WHERE table_name = 'app_user' AND subject LIKE 'test.student · %' AND details LIKE '%password: ••• → змінено%'));

SELECT test.check('Аудит', 'Аудит: bcrypt-хеші паролів у журнал змін не потрапляють',
    NOT EXISTS (SELECT 1 FROM change_log
                WHERE table_name = 'app_user'
                  AND (coalesce(old_data::text, '') || coalesce(new_data::text, '')) ~ '\$2[abxy]\$'));

SELECT count(*) AS audit_before FROM change_log WHERE table_name = 'app_user' \gset
SELECT count(*) FROM fn_app_login('test.root', 'Secret-123');
SELECT test.check('Аудит', 'Аудит: вхід (оновлення last_login_at) не створює записів',
    (SELECT count(*) FROM change_log WHERE table_name = 'app_user') = :audit_before);

-- Причина скасування: лише для скасованого заняття; викладач пише її разом зі статусом;
-- студент бачить її через v_lesson, але не читає колонку таблиці напряму
CALL test.expect_rows('Ролі', 'Викладач скасовує власне заняття з причиною',
    'tt_teacher', 'test.teacher',
    $q$UPDATE lesson_occurrence SET status = 'cancelled', cancel_reason = 'Хвороба викладача'
       WHERE slot_id = test.id('SL_G9')
         AND lesson_date = (SELECT min(lesson_date) + 7 FROM lesson_occurrence WHERE slot_id = test.id('SL_G9'))$q$,
    1);

CALL test.expect_error('Ролі', 'Причина лише для скасованого заняття (CHECK)',
    $q$UPDATE lesson_occurrence SET cancel_reason = 'Без підстав'
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-14'$q$,
    '23514', 'ck_occurrence_cancel_reason');

CALL test.expect_error('Ролі', 'Повернення статусу вимагає прибрати причину скасування (CHECK)',
    $q$UPDATE lesson_occurrence SET status = 'planned'
       WHERE slot_id = test.id('SL_G9')
         AND lesson_date = (SELECT min(lesson_date) + 7 FROM lesson_occurrence WHERE slot_id = test.id('SL_G9'))$q$,
    '23514', 'ck_occurrence_cancel_reason');

SELECT test.check('Ролі', 'Студент бачить причину скасування в розкладі (v_lesson)',
    test.as_role('tt_student', 'test.orphan',
        $q$SELECT EXISTS (SELECT 1 FROM v_lesson WHERE cancel_reason = 'Хвороба викладача')$q$));

CALL test.expect_error('Ролі', 'Колонку cancel_reason таблиці публічні ролі напряму не читають',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_student;
           PERFORM cancel_reason FROM lesson_occurrence;
       END $d$$q$,
    '42501');
