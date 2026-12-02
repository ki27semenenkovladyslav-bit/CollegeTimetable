-- =====================================================================
-- Тести: розклад (EXCLUDE, чисельник/знаменник, підгрупи, тригерні правила)
-- Базові слоти фікстури (семестр 2020, понеділок):
--   SL_DB_LEC  — пара 1, щотижня, G1, T1, ауд. 101
--   SL_T1_MATH — пара 2, чисельник, G1, T1, ауд. 301
--   SL_G2_MATH — пара 2, щотижня, G2, T2, ауд. 101
-- =====================================================================

SELECT test.check('Розклад', 'Слот отримує викладача, групу й підгрупи з навантаження (тригер)',
    (SELECT teacher_id = test.id('T1') AND group_id = test.id('G1') AND subgroups = int4range(1, 3)
     FROM schedule_slot WHERE id = test.id('SL_DB_LEC')));

SELECT test.check('Розклад', 'Віртуальна колонка week_kind (PostgreSQL 18)',
    (SELECT week_kind = 'чисельник' FROM schedule_slot WHERE id = test.id('SL_T1_MATH')));

CALL test.expect_error('Розклад', 'Конфлікт викладача: дві пари одночасно',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LAB1'), 1, 1, int4range(1, 3), test.id('R201'))$q$,
    '23P01', 'ex_slot_teacher');

CALL test.expect_error('Розклад', 'Конфлікт групи: пара підгрупи накладається на пару всієї групи',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LAB2'), 1, 1, int4range(1, 3), test.id('R201'))$q$,
    '23P01', 'ex_slot_group');

CALL test.expect_error('Розклад', 'Конфлікт аудиторії',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_G3_MATH'), 1, 1, int4range(1, 3), test.id('R101'))$q$,
    '23P01', 'ex_slot_classroom');

CALL test.expect_error('Розклад', '«Щотижня» конфліктує з чисельником того ж викладача',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LAB1'), 1, 2, int4range(1, 3), test.id('R201'))$q$,
    '23P01', 'ex_slot_teacher');

CALL test.expect_ok('Розклад', 'Чисельник: підгрупа 1 у комп''ютерному класі',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LAB1'), 2, 2, int4range(1, 2), test.id('R201'))$q$);
CALL test.expect_ok('Розклад', 'Знаменник: підгрупа 2 у тій самій клітинці й аудиторії',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LAB2'), 2, 2, int4range(2, 3), test.id('R201'))$q$);

CALL test.expect_ok('Розклад', 'Обидві підгрупи одночасно в різних аудиторіях (1/2)',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LAB1'), 3, 1, int4range(1, 2), test.id('R201'))$q$);
CALL test.expect_ok('Розклад', 'Обидві підгрупи одночасно в різних аудиторіях (2/2)',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LAB2'), 3, 1, int4range(1, 2), test.id('R202'))$q$);

CALL test.expect_error('Розклад', 'Пара всієї групи накладається на пари підгруп',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_MATH_LEC'), 3, 1, int4range(1, 3), test.id('R301'))$q$,
    '23P01', 'ex_slot_group');

CALL test.expect_error('Розклад', 'Позааудиторна робота (екзамен) не ставиться в сітку пар',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_EXAM'), 4, 1, int4range(1, 3), test.id('R101'))$q$,
    'TT030', 'rule_type_is_scheduled');

CALL test.expect_error('Розклад', 'Тип аудиторії: лабораторна з БД — лише в комп''ютерному класі',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_G3_LAB'), 4, 1, int4range(1, 3), test.id('R101'))$q$,
    'TT031', 'rule_room_type');

CALL test.expect_error('Розклад', 'Місткість: 30 студентів в аудиторії на 20 місць',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_MATH_LEC'), 4, 1, int4range(1, 3), test.id('R102'))$q$,
    'TT032', 'rule_room_capacity');

CALL test.expect_error('Розклад', 'Годин у розкладі не більше, ніж у навантаженні (32 + 32 > 32)',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_DB_LEC'), 4, 2, int4range(1, 3), test.id('R101'))$q$,
    'TT034', 'rule_schedule_hours');

CALL test.expect_ok('Розклад', 'П''ять пар у четвер (чисельник) для групи G3',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       SELECT test.id('W_G3_MATH'), 4, p, int4range(1, 2), test.id('R102') FROM generate_series(1, 5) AS p$q$);
CALL test.expect_error('Розклад', 'Шоста пара в чисельник — понад ліміт 5 пар на день',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_G3_MATH'), 4, 6, int4range(1, 2), test.id('R102'))$q$,
    'TT033', 'rule_max_pairs_per_day');
CALL test.expect_ok('Розклад', 'Шоста пара в знаменник дозволена (ліміт рахується для кожного тижня)',
    $q$INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
       VALUES (test.id('W_G3_MATH'), 4, 6, int4range(2, 3), test.id('R102'))$q$);

-- Складений FK з ON UPDATE CASCADE + повторна перевірка EXCLUDE
CALL test.expect_ok('Розклад', 'Зміна викладача в навантаженні каскадно переноситься в розклад',
    $q$UPDATE workload_assignment SET teacher_id = test.id('T3') WHERE id = test.id('W_G2_MATH')$q$);
SELECT test.check('Розклад', '… слот тепер має нового викладача',
    (SELECT teacher_id = test.id('T3') FROM schedule_slot WHERE id = test.id('SL_G2_MATH')));
CALL test.expect_error('Розклад', 'Каскадна заміна викладача перевіряється EXCLUDE (T1 зайнятий пн, 2 пара)',
    $q$UPDATE workload_assignment SET teacher_id = test.id('T1') WHERE id = test.id('W_G2_MATH')$q$,
    '23P01', 'ex_slot_teacher');
CALL test.expect_ok('Розклад', 'Пряма спроба змінити денормалізований teacher_id у слоті',
    $q$UPDATE schedule_slot SET teacher_id = test.id('T5') WHERE id = test.id('SL_DB_LEC')$q$);
SELECT test.check('Розклад', '… тригер повертає викладача з навантаження: дані не розходяться',
    (SELECT teacher_id = test.id('T1') FROM schedule_slot WHERE id = test.id('SL_DB_LEC')));

-- Зворотні перевірки (майбутній семестр 2090: G9, 30 студентів, ауд. 101 на 32 місця)
CALL test.expect_error('Зворотні перевірки', 'Зменшення місткості аудиторії, зайнятої в майбутньому розкладі',
    $q$UPDATE classroom SET capacity = 25 WHERE id = test.id('R101')$q$,
    'TT051', 'rule_classroom_in_use');
CALL test.expect_error('Зворотні перевірки', 'Зміна типу аудиторії, зайнятої в розкладі',
    $q$UPDATE classroom SET room_type_id = (SELECT id FROM room_type WHERE code = 'GYM') WHERE id = test.id('R101')$q$,
    'TT051', 'rule_classroom_in_use');
CALL test.expect_error('Зворотні перевірки', 'Збільшення групи понад місткість її аудиторії',
    $q$UPDATE study_group SET students_count = 34 WHERE id = test.id('G9')$q$,
    'TT052', 'rule_group_fits_rooms', true);
CALL test.expect_ok('Зворотні перевірки', 'Аудиторію, зайняту лише в минулих семестрах, змінювати можна',
    $q$UPDATE classroom SET capacity = 25 WHERE id = test.id('R301')$q$);
