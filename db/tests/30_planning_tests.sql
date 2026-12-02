-- =====================================================================
-- Тести: навчальний план і педагогічне навантаження
-- =====================================================================

-- Рядок плану
SELECT test.check('План', 'Лабораторна за замовчуванням ділиться на підгрупи',
    (SELECT by_subgroups FROM curriculum_item WHERE id = test.id('CI_DB_LAB')));
SELECT test.check('План', 'Лабораторна групи без підгруп — для всієї групи',
    (SELECT NOT by_subgroups FROM curriculum_item WHERE id = test.id('CI_G3_LAB')));
SELECT test.check('План', 'Практичне заняття за замовчуванням не ділиться',
    (SELECT NOT by_subgroups FROM curriculum_item WHERE id = test.id('CI_MATH_PRAC')));

CALL test.expect_error('План', 'Лекція не може проводитися по підгрупах',
    $q$INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
       VALUES (test.id('S1'), test.id('G2'), test.id('D_PHYS'), test.id('LT_LEC'), 32, true)$q$,
    'TT010', 'rule_split_allowed');

CALL test.expect_error('План', 'Поділ на підгрупи неможливий для групи без підгруп',
    $q$INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
       VALUES (test.id('S1'), test.id('G3'), test.id('D_MATH'), test.id('LT_PRAC'), 32, true)$q$,
    'TT010', 'rule_split_requires_subgroups');

CALL test.expect_error('План', 'Аудиторні години кратні тривалості пари (2 год)',
    $q$INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
       VALUES (test.id('S1'), test.id('G2'), test.id('D_PHYS'), test.id('LT_LEC'), 31, NULL)$q$,
    'TT011', 'rule_hours_per_pair');

CALL test.expect_ok('План', 'Позааудиторні години можуть бути непарними (екзамен 9 год)',
    $q$INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
       VALUES (test.id('S1'), test.id('G2'), test.id('D_PHYS'), test.id('LT_EXAM'), 9, NULL)$q$);

CALL test.expect_error('План', 'Група не навчається в цьому навчальному році (курс 11)',
    $q$INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
       VALUES (test.id('S2030'), test.id('G1'), test.id('D_PHYS'), test.id('LT_LEC'), 32, NULL)$q$,
    'TT012', 'rule_group_studies_in_year');

CALL test.expect_error('План', 'Дубль рядка плану',
    $q$INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
       VALUES (test.id('S1'), test.id('G1'), test.id('D_DB'), test.id('LT_LEC'), 32, NULL)$q$,
    '23505', 'uq_curriculum_item');

CALL test.expect_error('План', 'Не можна змінити поділ на підгрупи, коли розподілено навантаження',
    $q$UPDATE curriculum_item SET by_subgroups = false WHERE id = test.id('CI_DB_LAB')$q$,
    'TT013', 'rule_curriculum_locked');

CALL test.expect_error('План', 'Не можна зменшити години плану нижче вже розподілених',
    $q$UPDATE curriculum_item SET hours = 16 WHERE id = test.id('CI_DB_LEC')$q$,
    'TT021', 'rule_plan_hours');

-- Педагогічне навантаження
SELECT test.check('Навантаження', 'Семестр і група заповнюються тригером з рядка плану',
    (SELECT semester_id = test.id('S1') AND group_id = test.id('G1')
     FROM workload_assignment WHERE id = test.id('W_DB_LEC')));

CALL test.expect_ok('Навантаження', 'Хибна group_id від клієнта перезаписується значенням з плану',
    $q$INSERT INTO workload_assignment (curriculum_item_id, semester_id, group_id, teacher_id, hours)
       VALUES (test.id('CI_MATH_LEC'), test.id('S1'), test.id('G2'), test.id('T3'), 8)$q$);
SELECT test.check('Навантаження', '… група навантаження = група рядка плану',
    (SELECT group_id = test.id('G1') FROM workload_assignment
     WHERE curriculum_item_id = test.id('CI_MATH_LEC') AND teacher_id = test.id('T3')));

CALL test.expect_error('Навантаження', 'Для заняття по підгрупах потрібен номер підгрупи',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_DB_LAB'), test.id('T3'), 8)$q$,
    'TT020', 'rule_workload_subgroup');

CALL test.expect_error('Навантаження', 'Для заняття всієї групи підгрупу не вказують',
    $q$INSERT INTO workload_assignment (curriculum_item_id, subgroup_no, teacher_id, hours)
       VALUES (test.id('CI_MATH_PRAC'), 1, test.id('T3'), 8)$q$,
    'TT020', 'rule_workload_subgroup');

CALL test.expect_error('Навантаження', 'Неіснуюча підгрупа групи (складений FK group_id + subgroup_no)',
    $q$INSERT INTO workload_assignment (curriculum_item_id, subgroup_no, teacher_id, hours)
       VALUES (test.id('CI_DB_LAB'), 3, test.id('T3'), 8)$q$,
    '23503', 'fk_wa_subgroup');

CALL test.expect_ok('Навантаження', 'Рядок плану ділиться між двома викладачами (1/2)',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_MATH_PRAC'), test.id('T5'), 16)$q$);
CALL test.expect_ok('Навантаження', 'Рядок плану ділиться між двома викладачами (2/2)',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_MATH_PRAC'), test.id('T3'), 16)$q$);

CALL test.expect_error('Навантаження', 'Сума розподілених годин не перевищує план',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_MATH_PRAC'), test.id('T4'), 2)$q$,
    'TT021', 'rule_plan_hours');

CALL test.expect_error('Навантаження', 'UNIQUE NULLS NOT DISTINCT: повторне закріплення того самого викладача',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_MATH_LEC'), test.id('T5'), 8)$q$,
    '23505', 'uq_workload');

CALL test.expect_error('Навантаження', 'Викладач, звільнений до початку семестру',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_MATH_LEC'), test.id('T6'), 8)$q$,
    'TT022', 'rule_teacher_employment');

CALL test.expect_error('Навантаження', 'Звільнення до семестру з навантаженням (зворотна перевірка)',
    $q$UPDATE teacher SET dismissed_on = DATE '2020-08-31' WHERE id = test.id('T2')$q$,
    'TT022', 'rule_teacher_employment');

CALL test.expect_ok('Навантаження', 'Перевищення норми ставки дозволене з попередженням (0,5 ст.: 400 год)',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_BIG1'), test.id('T4'), 400)$q$);
CALL test.expect_ok('Навантаження', '… 800 год',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_BIG2'), test.id('T4'), 400)$q$);
SELECT test.check('Навантаження', 'v_teacher_load: статус «перевищення норми» (800 > 360 год)',
    (SELECT load_status = 'перевищення норми' AND assigned_hours = 800
     FROM v_teacher_load WHERE teacher_id = test.id('T4') AND academic_year_id = test.id('Y2020')));
CALL test.expect_error('Навантаження', 'Жорстка межа 1080 год (1,5 ставки): 1200 год заборонено',
    $q$INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
       VALUES (test.id('CI_BIG3'), test.id('T4'), 400)$q$,
    'TT023', 'rule_teacher_hard_limit');
