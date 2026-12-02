-- =====================================================================
-- 50. Функції предметної області (не тригерні)
-- Коди помилок бізнес-правил: SQLSTATE класу 'TT' (див. docs/error-codes.md).
-- =====================================================================

-- ---------------------------------------------------------------------
-- Підписи значень перелічуваних типів
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_category_name(p_category qualification_category)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT CASE p_category
               WHEN 'specialist' THEN 'спеціаліст'
               WHEN 'second'     THEN 'спеціаліст ІІ категорії'
               WHEN 'first'      THEN 'спеціаліст І категорії'
               WHEN 'higher'     THEN 'спеціаліст вищої категорії'
           END
$$;

CREATE FUNCTION fn_status_name(p_status lesson_status)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT CASE p_status
               WHEN 'planned'   THEN 'заплановано'
               WHEN 'conducted' THEN 'проведено'
               WHEN 'cancelled' THEN 'скасовано'
               WHEN 'replaced'  THEN 'заміна'
           END
$$;

CREATE FUNCTION fn_day_name(p_day integer)
RETURNS text LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT (ARRAY['Понеділок', 'Вівторок', 'Середа', 'Четвер', 'П''ятниця', 'Субота'])[p_day]
$$;

-- ---------------------------------------------------------------------
-- Шифр групи в заданому навчальному році: <курс><абревіатура><номер>, напр. 4КІ1
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_group_code(p_group_id integer, p_start_year integer)
RETURNS text LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT (p_start_year - g.admission_year + 1)::text || s.abbr || g.group_no::text
    FROM study_group g
    JOIN specialty s ON s.id = g.specialty_id
    WHERE g.id = p_group_id
$$;

-- ---------------------------------------------------------------------
-- Чи підходить тип приміщення для заняття:
--   профільне приміщення дисципліни (якщо вид заняття його вимагає і воно задане)
--   або один із допустимих типів для виду заняття.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_room_fits(p_lesson_type_id integer, p_discipline_id integer, p_room_type_id integer)
RETURNS boolean LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT CASE
               WHEN lt.uses_profile_room AND d.profile_room_type_id IS NOT NULL
                   THEN d.profile_room_type_id = p_room_type_id
               ELSE EXISTS (SELECT 1
                            FROM lesson_type_room_type x
                            WHERE x.lesson_type_id = p_lesson_type_id
                              AND x.room_type_id = p_room_type_id)
           END
    FROM lesson_type lt, discipline d
    WHERE lt.id = p_lesson_type_id
      AND d.id = p_discipline_id
$$;

-- ---------------------------------------------------------------------
-- Скільки академічних годин дає слот із заданим набором тижнів у семестрі:
-- кількість навчальних тижнів відповідної парності × години пари.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_slot_hours(p_semester_id integer, p_weeks int4range)
RETURNS integer LANGUAGE sql STABLE PARALLEL SAFE AS $$
    SELECT (SELECT hours_per_pair FROM policy) * count(*)::integer
    FROM study_week w
    WHERE w.semester_id = p_semester_id
      AND w.is_teaching
      AND p_weeks @> w.parity::integer
$$;

-- ---------------------------------------------------------------------
-- Кількість навчальних тижнів, на які припадає слот, за готовими лічильниками
-- непарних (чисельник) і парних (знаменник) тижнів семестру.
-- На відміну від fn_slot_hours, ця функція ВБУДОВУЄТЬСЯ (inline) у план: тіло — один вираз
-- без FROM, IMMUTABLE. Тому її можна викликати для мільйонів рядків без накладних витрат.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_teaching_weeks(p_weeks int4range, p_odd_weeks integer, p_even_weeks integer)
RETURNS integer LANGUAGE sql IMMUTABLE PARALLEL SAFE AS $$
    SELECT CASE WHEN p_weeks = int4range(1, 3) THEN p_odd_weeks + p_even_weeks
                WHEN p_weeks = int4range(1, 2) THEN p_odd_weeks
                WHEN p_weeks = int4range(2, 3) THEN p_even_weeks
                ELSE 0 END
$$;

-- ---------------------------------------------------------------------
-- Генерація тижнів семестру: перші p_teaching_weeks — навчальні, решта — сесія/практика.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_generate_study_weeks(p_semester_id integer, p_teaching_weeks integer)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    v_sem    semester;
    v_weeks  integer;
BEGIN
    SELECT * INTO v_sem FROM semester WHERE id = p_semester_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Семестр % не знайдено', p_semester_id USING ERRCODE = 'no_data_found';
    END IF;

    v_weeks := (v_sem.ends_on - v_sem.starts_on) / 7 + 1;

    INSERT INTO study_week (semester_id, week_no, is_teaching)
    SELECT p_semester_id, k, k <= p_teaching_weeks
    FROM generate_series(1, v_weeks) AS k
    ON CONFLICT (semester_id, week_no) DO NOTHING;

    RETURN v_weeks;
END;
$$;

-- ---------------------------------------------------------------------
-- Генерація журналу занять (статус planned) за шаблоном розкладу семестру.
-- Ідемпотентна (ON CONFLICT DO NOTHING); рядки вставляються в порядку дат,
-- тому фізичний порядок таблиці корелює з lesson_date (важливо для BRIN).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_generate_occurrences(p_semester_id integer)
RETURNS bigint LANGUAGE plpgsql AS $$
DECLARE
    v_count bigint;
BEGIN
    WITH ins AS (
        INSERT INTO lesson_occurrence (slot_id, lesson_date)
        SELECT s.id, sem.starts_on + 7 * (w.week_no - 1) + (s.day_of_week - 1)
        FROM schedule_slot s
        JOIN semester sem   ON sem.id = s.semester_id
        JOIN study_week w   ON w.semester_id = s.semester_id
                           AND w.is_teaching
                           AND s.weeks @> w.parity::integer
        WHERE s.semester_id = p_semester_id
        ORDER BY 2, s.pair_no, s.id
        ON CONFLICT (slot_id, lesson_date) DO NOTHING
        RETURNING 1
    )
    SELECT count(*) INTO v_count FROM ins;
    RETURN v_count;
END;
$$;

-- ---------------------------------------------------------------------
-- Вільні аудиторії на дату й пару (з урахуванням скасованих занять).
-- Оптимізований варіант (NOT EXISTS -> Anti Join); порівняння з NOT IN —
-- у лабораторії оптимізації (perf/queries).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_free_rooms(p_date date, p_pair integer,
                              p_min_capacity integer DEFAULT 1, p_room_type text DEFAULT NULL)
RETURNS TABLE (classroom_id smallint, building smallint, room_no text, room_type text, capacity smallint)
LANGUAGE sql STABLE AS $$
    SELECT r.id, r.building, r.room_no, rt.name, r.capacity
    FROM classroom r
    JOIN room_type rt ON rt.id = r.room_type_id
    WHERE r.capacity >= p_min_capacity
      AND (p_room_type IS NULL OR rt.code = p_room_type)
      AND NOT EXISTS (
            SELECT 1
            FROM lesson_occurrence o
            JOIN schedule_slot s ON s.id = o.slot_id
            WHERE o.lesson_date = p_date
              AND s.pair_no = p_pair
              AND s.classroom_id = r.id
              AND o.status <> 'cancelled')
    ORDER BY r.capacity, r.building, r.room_no
$$;
