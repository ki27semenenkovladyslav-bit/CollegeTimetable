-- =====================================================================
-- Тести: домени, CHECK, політика, календар, колація, комісії, групи
-- =====================================================================

-- Домени та CHECK
CALL test.expect_error('Довідники', 'ПІБ латиницею відхиляється доменом person_name',
    $q$INSERT INTO teacher (last_name, first_name, commission_id, position_id, hired_on)
       VALUES ('Ivanenko', 'Іван', test.id('C_IT'), 1, '2020-01-01')$q$,
    '23514', 'ck_person_name');

CALL test.expect_error('Довідники', 'ПІБ з російською літерою «ы» відхиляється',
    $q$INSERT INTO teacher (last_name, first_name, commission_id, position_id, hired_on)
       VALUES ('Рыбак', 'Іван', test.id('C_IT'), 1, '2020-01-01')$q$,
    '23514', 'ck_person_name');

CALL test.expect_ok('Довідники', 'ПІБ з апострофом і подвійне прізвище допустимі',
    $q$INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, hired_on)
       VALUES ('Лук''яненко-Мар''янчук', 'В''ячеслав', 'Юрійович', test.id('C_IT'), 1, '2020-01-01')$q$);

CALL test.expect_error('Довідники', 'Ставка 0,3 недопустима (крок 0,25)',
    $q$INSERT INTO teacher (last_name, first_name, commission_id, position_id, rate, hired_on)
       VALUES ('Ставченко', 'Іван', test.id('C_IT'), 1, 0.3, '2020-01-01')$q$,
    '23514', 'ck_teacher_rate');

CALL test.expect_error('Довідники', 'Дата звільнення раніше дати прийняття',
    $q$INSERT INTO teacher (last_name, first_name, commission_id, position_id, hired_on, dismissed_on)
       VALUES ('Датенко', 'Іван', test.id('C_IT'), 1, '2020-01-01', '2019-01-01')$q$,
    '23514', 'ck_teacher_employment');

CALL test.expect_error('Довідники', 'Політика: другий рядок неможливий (PK по boolean)',
    $q$INSERT INTO policy DEFAULT VALUES$q$, '23505', 'pk_policy');

CALL test.expect_error('Довідники', 'Політика: id = false заборонено',
    $q$INSERT INTO policy (id) VALUES (false)$q$, '23514', 'ck_policy_single_row');

SELECT test.check('Довідники', 'Граничне навантаження обчислюється: 720 × 1,5 = 1080',
    (SELECT hard_limit_hours = 1080 FROM policy));

-- Календар
CALL test.expect_error('Календар', 'Пари в розкладі дзвінків не перетинаються (EXCLUDE за time_range)',
    $q$INSERT INTO pair_slot VALUES (7, '17:00', '18:20')$q$, '23P01', 'ex_pair_slot_overlap');

CALL test.expect_ok('Календар', 'Сьома пара після шостої',
    $q$INSERT INTO pair_slot VALUES (7, '17:50', '19:10')$q$);

CALL test.expect_error('Календар', 'Навчальні роки не перетинаються (EXCLUDE за daterange)',
    $q$INSERT INTO academic_year (start_year, starts_on, ends_on) VALUES (2021, '2021-06-01', '2022-05-31')$q$,
    '23P01', 'ex_academic_year_overlap');

CALL test.expect_error('Календар', 'Семестр починається з понеділка',
    $q$INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
       VALUES (test.id('Y2030'), 2, date_trunc('week', DATE '2031-02-05')::date + 1, DATE '2031-05-31')$q$,
    '23514', 'ck_semester_monday');

CALL test.expect_error('Календар', 'Семестр не виходить за межі навчального року',
    $q$INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
       VALUES (test.id('Y2030'), 2, date_trunc('week', DATE '2031-05-01')::date, DATE '2031-08-31')$q$,
    'TT001', 'rule_semester_in_year');

CALL test.expect_error('Календар', 'Семестри не перетинаються',
    $q$INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
       VALUES (test.id('Y2020'), 2, date_trunc('week', DATE '2020-12-01')::date, DATE '2021-05-30')$q$,
    '23P01', 'ex_semester_overlap');

CALL test.expect_error('Календар', 'Тиждень не виходить за межі семестру',
    $q$INSERT INTO study_week (semester_id, week_no) VALUES (test.id('S1'), 25)$q$,
    'TT001', 'rule_week_in_semester');

SELECT test.check('Календар', 'Семестр 2020: 17 тижнів, 16 навчальних, парність чергується',
    (SELECT count(*) = 17 AND count(*) FILTER (WHERE is_teaching) = 16
            AND bool_and(parity = 2 - week_no % 2)
     FROM study_week WHERE semester_id = test.id('S1')));

-- Колація
SELECT test.check('Колація', 'ICU uk-UA: українська абетка (Ґ після Г, Є після Е, І/Ї після И)',
    (SELECT string_agg(n, ',' ORDER BY n)
     FROM unnest(ARRAY['Їжак', 'Іваненко', 'Єрмак', 'Ґудзь', 'Гнатюк', 'Абрамов', 'Иванів']) AS n)
    = 'Абрамов,Гнатюк,Ґудзь,Єрмак,Иванів,Іваненко,Їжак');

-- Циклові комісії: голова — член комісії (складений FK, відкладений)
CALL test.expect_error('Комісії', 'Голова комісії має бути її членом',
    $q$UPDATE cycle_commission SET head_teacher_id = test.id('T5') WHERE id = test.id('C_IT')$q$,
    '23503', 'fk_commission_head');

CALL test.expect_ok('Комісії', 'Призначення голови — члена комісії',
    $q$UPDATE cycle_commission SET head_teacher_id = test.id('T1') WHERE id = test.id('C_IT')$q$);

CALL test.expect_error('Комісії', 'Голову не можна перевести в іншу комісію',
    $q$UPDATE teacher SET commission_id = test.id('C_MATH') WHERE id = test.id('T1')$q$,
    '23503', 'fk_commission_head');

CALL test.expect_ok('Комісії', 'SET CONSTRAINTS … DEFERRED: переведення голови і призначення нового в одній транзакції',
    $q$DO $d$
       BEGIN
           SET CONSTRAINTS fk_commission_head DEFERRED;
           UPDATE teacher SET commission_id = test.id('C_MATH') WHERE id = test.id('T1');
           UPDATE cycle_commission SET head_teacher_id = test.id('T2') WHERE id = test.id('C_IT');
       END $d$$q$, true);

-- Групи та підгрупи (відкладений тригер-обмеження)
CALL test.expect_error('Групи', 'Група з однією підгрупою відхиляється під час COMMIT',
    $q$DO $d$
       DECLARE g integer;
       BEGIN
           INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
           VALUES ((SELECT id FROM specialty WHERE code = '123'), 2020, 5, 20) RETURNING id INTO g;
           INSERT INTO subgroup VALUES (g, 1, 20);
       END $d$$q$,
    'TT050', 'rule_subgroups_complete', true);

CALL test.expect_error('Групи', 'Сума студентів підгруп = кількості студентів групи',
    $q$DO $d$
       DECLARE g integer;
       BEGIN
           INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
           VALUES ((SELECT id FROM specialty WHERE code = '123'), 2020, 6, 20) RETURNING id INTO g;
           INSERT INTO subgroup VALUES (g, 1, 10), (g, 2, 9);
       END $d$$q$,
    'TT050', 'rule_subgroups_sum', true);

CALL test.expect_ok('Групи', 'Група з двома коректними підгрупами (перевірка відкладена до COMMIT)',
    $q$DO $d$
       DECLARE g integer;
       BEGIN
           INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
           VALUES ((SELECT id FROM specialty WHERE code = '123'), 2020, 7, 20) RETURNING id INTO g;
           INSERT INTO subgroup VALUES (g, 1, 10);
           INSERT INTO subgroup VALUES (g, 2, 10);
       END $d$$q$, true);

CALL test.expect_error('Групи', 'Зміна чисельності групи без зміни підгруп',
    $q$UPDATE study_group SET students_count = 31 WHERE id = test.id('G1')$q$,
    'TT050', 'rule_subgroups_sum', true);
