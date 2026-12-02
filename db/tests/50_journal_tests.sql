-- =====================================================================
-- Тести: журнал занять (statement-level тригери з transition tables)
-- Семестр 2020: 07.09.2020 — понеділок 1-го тижня (чисельник)
-- =====================================================================

SELECT test.check('Журнал', 'fn_generate_occurrences: кількість занять = Σ(16 для «щотижня», 8 для чис./знам.)',
    (SELECT fn_generate_occurrences(test.id('S1'))
            = (SELECT sum(CASE WHEN weeks = int4range(1, 3) THEN 16 ELSE 8 END)
               FROM schedule_slot WHERE semester_id = test.id('S1'))));

SELECT test.check('Журнал', 'Повторна генерація ідемпотентна (ON CONFLICT DO NOTHING)',
    (SELECT fn_generate_occurrences(test.id('S1')) = 0));

SELECT test.check('Журнал', 'Заняття не потрапляють на тиждень сесії',
    NOT EXISTS (SELECT 1 FROM lesson_occurrence WHERE lesson_date >= DATE '2020-12-28'));

CALL test.expect_error('Журнал', 'Дата не збігається з днем тижня слоту',
    $q$INSERT INTO lesson_occurrence (slot_id, lesson_date) VALUES (test.id('SL_DB_LEC'), DATE '2020-09-08')$q$,
    'TT040', 'rule_occurrence_date');

CALL test.expect_error('Журнал', 'Дата припадає на ненавчальний тиждень (сесія)',
    $q$INSERT INTO lesson_occurrence (slot_id, lesson_date) VALUES (test.id('SL_DB_LEC'), DATE '2020-12-28')$q$,
    'TT040', 'rule_occurrence_date');

CALL test.expect_error('Журнал', 'Чисельниковий слот у тиждень-знаменник',
    $q$INSERT INTO lesson_occurrence (slot_id, lesson_date) VALUES (test.id('SL_T1_MATH'), DATE '2020-09-14')$q$,
    'TT040', 'rule_occurrence_date');

CALL test.expect_error('Журнал', 'Статус «заміна» без замінювача (CHECK)',
    $q$UPDATE lesson_occurrence SET status = 'replaced'
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-07'$q$,
    '23514', 'ck_occurrence_substitute');

CALL test.expect_error('Журнал', 'Замінювач не може бути викладачем за розкладом',
    $q$UPDATE lesson_occurrence SET status = 'replaced', substitute_teacher_id = test.id('T1')
       WHERE slot_id = test.id('SL_DB_LEC') AND lesson_date = DATE '2020-09-07'$q$,
    'TT041', 'rule_substitute_available');

CALL test.expect_error('Журнал', 'Замінювач зайнятий власною парою в цей час',
    $q$UPDATE lesson_occurrence SET status = 'replaced', substitute_teacher_id = test.id('T1')
       WHERE slot_id = test.id('SL_G2_MATH') AND lesson_date = DATE '2020-09-07'$q$,
    'TT041', 'rule_substitute_available');

CALL test.expect_ok('Журнал', 'Коректна заміна (вільний викладач)',
    $q$UPDATE lesson_occurrence SET status = 'replaced', substitute_teacher_id = test.id('T2')
       WHERE slot_id = test.id('SL_G2_MATH') AND lesson_date = DATE '2020-09-07'$q$);

CALL test.expect_error('Журнал', 'Одна людина не проводить дві заміни одночасно',
    $q$UPDATE lesson_occurrence SET status = 'replaced', substitute_teacher_id = test.id('T2')
       WHERE slot_id = test.id('SL_T1_MATH') AND lesson_date = DATE '2020-09-07'$q$,
    'TT041', 'rule_substitute_available');

SELECT test.check('Журнал', 'Години заміни зараховуються замінювачу (v_teacher_load)',
    (SELECT conducted_hours = 2 FROM v_teacher_load
     WHERE teacher_id = test.id('T2') AND academic_year_id = test.id('Y2020')));

CALL test.expect_ok('Журнал', 'Заняття до дати звільнення викладача проводиться',
    $q$UPDATE lesson_occurrence SET status = 'conducted'
       WHERE slot_id = test.id('SL_T7') AND lesson_date = DATE '2020-11-27'$q$);

CALL test.expect_error('Журнал', 'Після дати звільнення викладач заняття не проводить',
    $q$UPDATE lesson_occurrence SET status = 'conducted'
       WHERE slot_id = test.id('SL_T7') AND lesson_date = DATE '2020-12-04'$q$,
    'TT041', 'rule_teacher_employed_on_date');

SELECT test.check('Журнал', 'Генерація занять майбутнього семестру (2090)',
    (SELECT fn_generate_occurrences(test.id('S9')) = 16));

CALL test.expect_error('Журнал', 'Заняття в майбутньому не може бути проведеним',
    $q$UPDATE lesson_occurrence SET status = 'conducted'
       WHERE slot_id = test.id('SL_G9')
         AND lesson_date = (SELECT min(lesson_date) FROM lesson_occurrence WHERE slot_id = test.id('SL_G9'))$q$,
    'TT042', 'rule_occurrence_not_future');

CALL test.expect_ok('Журнал', 'Скасувати майбутнє заняття можна',
    $q$UPDATE lesson_occurrence SET status = 'cancelled', note = 'Перенесено'
       WHERE slot_id = test.id('SL_G9')
         AND lesson_date = (SELECT min(lesson_date) FROM lesson_occurrence WHERE slot_id = test.id('SL_G9'))$q$);

CALL test.expect_error('Журнал', 'Слот із заняттями в журналі не можна видалити (історія захищена)',
    $q$DELETE FROM workload_assignment WHERE id = test.id('W_T7')$q$,
    '23503', 'fk_occurrence_slot');
