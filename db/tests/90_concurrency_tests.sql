-- =====================================================================
-- Тести: конкурентний доступ — ДВА ОДНОЧАСНІ СЕАНСИ PostgreSQL (через dblink).
-- Сеанс А відкриває транзакцію і змінює дані, не фіксуючи їх; сеанс Б тим часом виконує
-- конфліктну зміну асинхронно (dblink_send_query). Перевіряємо, що Б ЧЕКАЄ (wait_event_type = Lock),
-- а після COMMIT / ROLLBACK сеансу А отримує правильний результат — і що жодного deadlock немає.
--   • EXCLUDE USING gist (аудиторія): дві постановки в ту саму аудиторію одночасно;
--   • FOR NO KEY UPDATE у тригері навантаження: «втрачене оновлення» межі викладача (TT023)
--     і годин рядка плану (TT021) неможливе, бо другий сеанс бачить зафіксовані години першого.
-- dblink встановлюється лише в тимчасову тестову БД (схема test).
-- =====================================================================
CREATE EXTENSION IF NOT EXISTS dblink SCHEMA test;

CREATE FUNCTION test.session_conn(p_name text) RETURNS text LANGUAGE sql AS $$
    SELECT format('dbname=%s user=postgres application_name=%s', current_database(), p_name)
$$;

-- Чи чекає сеанс на блокування (до 2 с; статистику активності перечитуємо щоразу)
CREATE FUNCTION test.waits_for_lock(p_app text) RETURNS boolean LANGUAGE plpgsql AS $$
BEGIN
    FOR i IN 1..100 LOOP
        PERFORM pg_stat_clear_snapshot();
        IF EXISTS (SELECT 1 FROM pg_stat_activity WHERE application_name = p_app AND wait_event_type = 'Lock') THEN
            RETURN true;
        END IF;
        PERFORM pg_sleep(0.02);
    END LOOP;
    RETURN false;
END;
$$;

-- Результат асинхронної команди: 'OK' або текст помилки (з'єднання звільняється)
CREATE FUNCTION test.finish(p_conn text) RETURNS text LANGUAGE plpgsql AS $$
DECLARE
    v_message text;
BEGIN
    PERFORM * FROM test.dblink_get_result(p_conn, false) AS t(status text);
    v_message := test.dblink_error_message(p_conn);
    PERFORM * FROM test.dblink_get_result(p_conn, false) AS t(status text);
    RETURN v_message;
END;
$$;

-- Дані сценаріїв (семестр 2020): дві лекції різних груп і викладачів, рядки плану для навантаження
DO $fx$
DECLARE
    v_id integer;
BEGIN
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours)
    VALUES (test.id('S1'), test.id('G2'), test.id('D_PHYS'), test.id('LT_LEC'), 64) RETURNING id INTO v_id;
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (v_id, test.id('T2'), 64) RETURNING id INTO v_id;
    PERFORM test.put('W_C_A', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours)
    VALUES (test.id('S1'), test.id('G3'), test.id('D_PHYS'), test.id('LT_LEC'), 64) RETURNING id INTO v_id;
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (v_id, test.id('T3'), 64) RETURNING id INTO v_id;
    PERFORM test.put('W_C_B', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours)
    VALUES (test.id('S1'), test.id('G3'), test.id('D_AUDIT'), test.id('LT_EXAM'), 400) RETURNING id INTO v_id;
    PERFORM test.put('CI_C_LIMIT', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours)
    VALUES (test.id('S1'), test.id('G3'), test.id('D_FIN'), test.id('LT_EXAM'), 400) RETURNING id INTO v_id;
    PERFORM test.put('CI_C_PLAN', v_id);
END $fx$;

SELECT test.dblink_connect('a', test.session_conn('tt_conc_a'));
SELECT test.dblink_connect('b', test.session_conn('tt_conc_b'));

-- 1. Аудиторія: А ставить лекцію у вівторок 4-ю парою в ауд. 301 і ще не зафіксувала; Б — іншу лекцію
--    (інша група, інший викладач) у ту саму аудиторію й час.
SELECT test.dblink_exec('a', 'BEGIN');
SELECT test.dblink_exec('a', format(
    'INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id) VALUES (%s, 2, 4, ''[1,3)'', %s)',
    test.id('W_C_A'), test.id('R301')));
SELECT test.dblink_send_query('b', format(
    'INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id) VALUES (%s, 2, 4, ''[1,3)'', %s)',
    test.id('W_C_B'), test.id('R301')));
SELECT test.check('Конкурентність', 'EXCLUDE: сеанс Б чекає на незафіксоване заняття сеансу А в тій самій аудиторії',
    test.waits_for_lock('tt_conc_b'));
SELECT test.dblink_exec('a', 'COMMIT');
SELECT test.check('Конкурентність', 'EXCLUDE: після COMMIT сеансу А сеанс Б отримує 23P01 ex_slot_classroom (а не deadlock)',
    r LIKE '%ex_slot_classroom%' AND r NOT LIKE '%deadlock%', r)
FROM test.finish('b') r;

-- 2. Те саме, але А відкочує зміну: Б, дочекавшись, успішно ставить своє заняття
SELECT test.dblink_exec('a', 'BEGIN');
SELECT test.dblink_exec('a', format(
    'INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id) VALUES (%s, 2, 5, ''[1,3)'', %s)',
    test.id('W_C_A'), test.id('R301')));
SELECT test.dblink_send_query('b', format(
    'INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id) VALUES (%s, 2, 5, ''[1,3)'', %s)',
    test.id('W_C_B'), test.id('R301')));
SELECT test.check('Конкурентність', 'EXCLUDE: сеанс Б знову чекає на рішення сеансу А',
    test.waits_for_lock('tt_conc_b'));
SELECT test.dblink_exec('a', 'ROLLBACK');
-- Результат Б — окремою командою: знімок даних наступної команди вже бачить зафіксоване сеансом Б
SELECT test.finish('b') AS conc_result \gset
SELECT test.check('Конкурентність', 'EXCLUDE: після ROLLBACK сеансу А заняття сеансу Б збережено',
    :'conc_result' = 'OK'
    AND EXISTS (SELECT 1 FROM schedule_slot WHERE workload_id = test.id('W_C_B') AND day_of_week = 2 AND pair_no = 5),
    :'conc_result');

-- 3. Межа навантаження викладача: у T4 вже 800 год (межа 1080). А і Б одночасно додають по 200 год
--    за різними рядками плану: кожна зміна окремо допустима, разом — 1200 год.
SELECT test.dblink_exec('a', 'BEGIN');
SELECT test.dblink_exec('a', format(
    'INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours) VALUES (%s, %s, 200)',
    test.id('CI_BIG3'), test.id('T4')));
SELECT test.dblink_send_query('b', format(
    'INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours) VALUES (%s, %s, 200)',
    test.id('CI_C_LIMIT'), test.id('T4')));
SELECT test.check('Конкурентність', 'FOR NO KEY UPDATE: сеанс Б чекає на рядок викладача, заблокований тригером сеансу А',
    test.waits_for_lock('tt_conc_b'));
SELECT test.dblink_exec('a', 'COMMIT');
SELECT test.check('Конкурентність', 'FOR NO KEY UPDATE: Б бачить зафіксовані 200 год сеансу А → TT023 (1200 > 1080), без deadlock',
    r LIKE '%перевищить граничні%' AND r NOT LIKE '%deadlock%', r)
FROM test.finish('b') r;
SELECT test.check('Конкурентність', 'Інваріант межі збережено: у T4 рівно 1000 год за 2020/2021',
    (SELECT sum(w.hours) = 1000 FROM workload_assignment w JOIN semester s ON s.id = w.semester_id
     WHERE w.teacher_id = test.id('T4') AND s.academic_year_id = test.id('Y2020')));

-- 4. Години рядка плану: два диспетчери одночасно розподіляють ТОЙ САМИЙ рядок (400 год) по 300 год
--    різним викладачам. Тригер блокує рядок плану першим (порядок curriculum_item → teacher).
SELECT test.dblink_exec('a', 'BEGIN');
SELECT test.dblink_exec('a', format(
    'INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours) VALUES (%s, %s, 300)',
    test.id('CI_C_PLAN'), test.id('T2')));
SELECT test.dblink_send_query('b', format(
    'INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours) VALUES (%s, %s, 300)',
    test.id('CI_C_PLAN'), test.id('T3')));
SELECT test.check('Конкурентність', 'FOR NO KEY UPDATE: сеанс Б чекає на рядок плану, заблокований сеансом А',
    test.waits_for_lock('tt_conc_b'));
SELECT test.dblink_exec('a', 'COMMIT');
SELECT test.check('Конкурентність', 'FOR NO KEY UPDATE: Б бачить 300 год сеансу А → TT021 (600 > 400 за планом), без deadlock',
    r LIKE '%Розподілено%за планом%' AND r NOT LIKE '%deadlock%', r)
FROM test.finish('b') r;

SELECT test.dblink_disconnect('a');
SELECT test.dblink_disconnect('b');
