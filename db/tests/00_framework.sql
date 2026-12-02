-- =====================================================================
-- Мінімальний фреймворк тестів (без зовнішніх розширень на кшталт pgTAP).
-- Кожен CALL виконується у власній транзакції (autocommit psql):
--   test.expect_error — команда МАЄ впасти з очікуваним SQLSTATE (і правилом);
--                       будь-які її зміни відкочуються;
--   test.expect_ok    — команда має виконатися (зміни зберігаються для наступних тестів);
--   test.check        — довільна булева умова.
-- p_deferred = true — після команди виконати SET CONSTRAINTS ALL IMMEDIATE,
-- щоб перевірити ВІДКЛАДЕНІ обмеження ще до COMMIT.
-- =====================================================================
CREATE SCHEMA test;
GRANT USAGE ON SCHEMA test TO PUBLIC;

CREATE TABLE test.result (
    id      serial  PRIMARY KEY,
    suite   text    NOT NULL,
    name    text    NOT NULL,
    ok      boolean NOT NULL,
    detail  text
);

-- Ідентифікатори об'єктів фікстури за символьними ключами (T1, G1, W_DB_LEC, …)
CREATE TABLE test.fx (
    key  text    PRIMARY KEY,
    id   integer NOT NULL
);
GRANT SELECT ON ALL TABLES IN SCHEMA test TO PUBLIC;
GRANT INSERT ON test.result TO PUBLIC;
GRANT USAGE ON ALL SEQUENCES IN SCHEMA test TO PUBLIC;

CREATE FUNCTION test.id(p_key text) RETURNS integer LANGUAGE plpgsql STABLE AS $$
DECLARE
    v integer;
BEGIN
    SELECT id INTO v FROM test.fx WHERE key = p_key;
    IF v IS NULL THEN
        RAISE EXCEPTION 'Fixture key "%" not found', p_key;
    END IF;
    RETURN v;
END;
$$;

CREATE FUNCTION test.put(p_key text, p_id integer) RETURNS integer LANGUAGE sql AS $$
    INSERT INTO test.fx (key, id) VALUES (p_key, p_id)
    ON CONFLICT (key) DO UPDATE SET id = EXCLUDED.id
    RETURNING id
$$;

CREATE PROCEDURE test.expect_error(p_suite text, p_name text, p_sql text, p_sqlstate text,
                                   p_rule text DEFAULT NULL, p_deferred boolean DEFAULT false)
LANGUAGE plpgsql AS $$
DECLARE
    v_state text;
    v_msg   text;
    v_rule  text;
BEGIN
    BEGIN
        EXECUTE p_sql;
        IF p_deferred THEN
            SET CONSTRAINTS ALL IMMEDIATE;
        END IF;
        -- Команда не впала: штучна помилка відкочує її зміни і фіксує провал тесту
        RAISE EXCEPTION '__statement_succeeded__' USING ERRCODE = 'TTZZZ';
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE,
                                v_msg   = MESSAGE_TEXT,
                                v_rule  = CONSTRAINT_NAME;
    END;

    INSERT INTO test.result (suite, name, ok, detail)
    VALUES (p_suite, p_name,
            v_state = p_sqlstate AND (p_rule IS NULL OR v_rule = p_rule),
            CASE WHEN v_state = 'TTZZZ'
                     THEN 'очікувалась помилка ' || p_sqlstate || coalesce(' [' || p_rule || ']', '')
                          || ', але команда виконалась'
                 ELSE v_state || coalesce(' [' || nullif(v_rule, '') || ']', '') || ': ' || v_msg
            END);
END;
$$;

CREATE PROCEDURE test.expect_ok(p_suite text, p_name text, p_sql text, p_deferred boolean DEFAULT false)
LANGUAGE plpgsql AS $$
DECLARE
    v_state text;
    v_msg   text;
BEGIN
    BEGIN
        EXECUTE p_sql;
        IF p_deferred THEN
            SET CONSTRAINTS ALL IMMEDIATE;
        END IF;
        INSERT INTO test.result (suite, name, ok, detail) VALUES (p_suite, p_name, true, 'ok');
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
        INSERT INTO test.result (suite, name, ok, detail)
        VALUES (p_suite, p_name, false, 'неочікувана помилка ' || v_state || ': ' || v_msg);
    END;
END;
$$;

CREATE FUNCTION test.check(p_suite text, p_name text, p_ok boolean, p_detail text DEFAULT NULL)
RETURNS void LANGUAGE sql AS $$
    INSERT INTO test.result (suite, name, ok, detail)
    VALUES (p_suite, p_name, coalesce(p_ok, false),
            coalesce(p_detail, CASE WHEN p_ok THEN 'ok' ELSE 'умова не виконана' END))
$$;

-- Команда від імені ролі застосунку з ідентичністю користувача (timetable.app_user):
-- перевіряє кількість змінених рядків — RLS «ховає» чужі рядки, тож UPDATE чужого = 0 рядків.
-- Зміни зберігаються для наступних тестів (як у expect_ok).
CREATE PROCEDURE test.expect_rows(p_suite text, p_name text, p_role text, p_app_user text,
                                  p_sql text, p_rows integer)
LANGUAGE plpgsql AS $$
DECLARE
    v_rows  integer;
    v_state text;
    v_msg   text;
BEGIN
    BEGIN
        PERFORM set_config('timetable.app_user', p_app_user, true);
        EXECUTE format('SET LOCAL ROLE %I', p_role);
        EXECUTE p_sql;
        GET DIAGNOSTICS v_rows = ROW_COUNT;
        RESET ROLE;
        INSERT INTO test.result (suite, name, ok, detail)
        VALUES (p_suite, p_name, v_rows = p_rows,
                format('змінено рядків: %s (очікувалось %s)', v_rows, p_rows));
    EXCEPTION WHEN OTHERS THEN
        GET STACKED DIAGNOSTICS v_state = RETURNED_SQLSTATE, v_msg = MESSAGE_TEXT;
        INSERT INTO test.result (suite, name, ok, detail)
        VALUES (p_suite, p_name, false, 'неочікувана помилка ' || v_state || ': ' || v_msg);
    END;
END;
$$;

-- Булевий запит від імені ролі застосунку (для test.check); помилка → NULL (тест провалено)
CREATE FUNCTION test.as_role(p_role text, p_app_user text, p_sql text) RETURNS boolean
LANGUAGE plpgsql AS $$
DECLARE
    v boolean;
BEGIN
    BEGIN
        PERFORM set_config('timetable.app_user', p_app_user, true);
        EXECUTE format('SET LOCAL ROLE %I', p_role);
        EXECUTE p_sql INTO v;
        RESET ROLE;
    EXCEPTION WHEN OTHERS THEN
        RAISE WARNING 'test.as_role(%): % %', p_role, SQLSTATE, SQLERRM;
        v := NULL;
    END;
    RETURN v;
END;
$$;
