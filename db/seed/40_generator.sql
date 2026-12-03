-- =====================================================================
-- Генератор реалістичних даних (схема seed).
--   small: 2025/26–2026/27, по 1 групі на спеціальність у наборі  (~40 груп)
--   large: 2014/15–2026/27, по 7 груп на спеціальність у наборі   (~900 груп,
--          ~1,5 млн рядків у lesson_occurrence — для EXPLAIN ANALYZE)
--
-- Генератор НЕ обходить обмеження: усі дані проходять крізь ті самі
-- CHECK / FK / EXCLUDE / тригери, що й дані з вебінтерфейсу.
-- Відтворюваність: setseed(p_seed) + детермінований порядок обробки.
-- =====================================================================

CREATE TABLE seed.run_log (
    id    serial      PRIMARY KEY,
    at    timestamptz NOT NULL DEFAULT clock_timestamp(),
    step  text        NOT NULL,
    info  text
);

CREATE FUNCTION seed.log(p_step text, p_info text DEFAULT NULL)
RETURNS void LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO seed.run_log (step, info) VALUES (p_step, p_info);
    RAISE NOTICE '[%] % %', to_char(clock_timestamp(), 'HH24:MI:SS'), p_step, coalesce(p_info, '');
END;
$$;

-- ---------------------------------------------------------------------
-- Календар: навчальні роки, семестри (16 навчальних тижнів), тижні
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_calendar(p_first integer, p_last integer)
LANGUAGE plpgsql AS $$
DECLARE
    v_year_id  smallint;
    v_sem_id   smallint;
    v_start    date;
BEGIN
    FOR y IN p_first .. p_last LOOP
        INSERT INTO academic_year (start_year, starts_on, ends_on)
        VALUES (y, make_date(y, 9, 1), make_date(y + 1, 6, 30))
        RETURNING id INTO v_year_id;

        -- 1 семестр: з першого понеділка вересня, 16 навчальних тижнів + тиждень сесії
        v_start := date_trunc('week', make_date(y, 9, 1) + 6)::date;
        INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
        VALUES (v_year_id, 1, v_start, v_start + 17 * 7 - 1)
        RETURNING id INTO v_sem_id;
        PERFORM fn_generate_study_weeks(v_sem_id, 16);

        -- 2 семестр: після зимових канікул, 16 навчальних тижнів + 2 тижні практики/сесії
        v_start := date_trunc('week', make_date(y + 1, 1, 19) + 6)::date;
        INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
        VALUES (v_year_id, 2, v_start, v_start + 18 * 7 - 1)
        RETURNING id INTO v_sem_id;
        PERFORM fn_generate_study_weeks(v_sem_id, 16);
    END LOOP;
    PERFORM seed.log('calendar', format('навчальних років: %s', p_last - p_first + 1));
END;
$$;

-- ---------------------------------------------------------------------
-- Групи (18–30 студентів) і підгрупи (навпіл)
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_groups(p_adm_first integer, p_adm_last integer, p_per_specialty integer)
LANGUAGE plpgsql AS $$
BEGIN
    INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
    SELECT sp.id, y, n, 18 + floor(random() * 13)::integer
    FROM specialty sp
    CROSS JOIN generate_series(p_adm_first, p_adm_last) AS y
    CROSS JOIN generate_series(1, p_per_specialty) AS n
    ORDER BY y, sp.code, n;

    INSERT INTO subgroup (group_id, subgroup_no, students_count)
    SELECT g.id, s.no,
           CASE s.no WHEN 1 THEN ceil(g.students_count / 2.0) ELSE floor(g.students_count / 2.0) END
    FROM study_group g
    CROSS JOIN (VALUES (1), (2)) AS s(no)
    WHERE g.students_count >= 16;

    PERFORM seed.log('groups', format('груп: %s, підгруп: %s',
                                   (SELECT count(*) FROM study_group), (SELECT count(*) FROM subgroup)));
END;
$$;

-- ---------------------------------------------------------------------
-- Навчальні плани за шаблонами (загальні + фахові дисципліни, екзамени,
-- консультації, курсові роботи)
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_curriculum(p_first integer, p_last integer)
LANGUAGE plpgsql AS $$
DECLARE
    v_missing text;
BEGIN
    SELECT string_agg(DISTINCT x.discipline, ', ') INTO v_missing
    FROM (SELECT discipline FROM seed.general_plan
          UNION
          SELECT discipline FROM seed.specialty_plan) AS x
    WHERE NOT EXISTS (SELECT 1 FROM discipline d WHERE d.name = x.discipline);
    IF v_missing IS NOT NULL THEN
        RAISE EXCEPTION 'Дисципліни з шаблонів відсутні в довіднику: %', v_missing;
    END IF;

    WITH gs AS (
        SELECT s.id AS semester_id, g.id AS group_id, g.students_count, sp.code AS specialty_code,
               ((y.start_year - g.admission_year) * 2 + s.term)::smallint AS k
        FROM semester s
        JOIN academic_year y ON y.id = s.academic_year_id
        JOIN study_group g   ON y.start_year - g.admission_year + 1 BETWEEN 1 AND g.study_years
        JOIN specialty sp    ON sp.id = g.specialty_id
        WHERE y.start_year BETWEEN p_first AND p_last
    ), plan AS (
        SELECT gs.semester_id, gs.group_id, gs.students_count, gp.discipline,
               gp.lec, gp.prac, gp.lab, gp.prac_split, gp.exam, false AS coursework
        FROM gs
        JOIN seed.general_plan gp ON gp.k = gs.k
        UNION ALL
        SELECT gs.semester_id, gs.group_id, gs.students_count, p.discipline,
               2,
               CASE WHEN p.pattern IN ('T', 'S') THEN 2 ELSE 0 END,
               CASE WHEN p.pattern = 'L' THEN 2 ELSE 0 END,
               p.pattern = 'S',
               p.ord - w.ord_from < 2,                               -- перші дві дисципліни вікна — з екзаменом
               gs.k IN (6, 7) AND p.ord = w.ord_from                 -- курсова робота на 3 і 4 курсах
        FROM gs
        JOIN seed.window w          ON w.k = gs.k
        JOIN seed.specialty_plan p  ON p.specialty_code = gs.specialty_code
                                   AND p.ord BETWEEN w.ord_from AND w.ord_to
    )
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    SELECT pl.semester_id, pl.group_id, d.id, lt.id, x.hours, x.split
    FROM plan pl
    JOIN discipline d ON d.name = pl.discipline
    CROSS JOIN LATERAL (VALUES
        ('LEC',  pl.lec  * 16, NULL::boolean),
        ('PRAC', pl.prac * 16, pl.prac_split),
        ('LAB',  pl.lab  * 16, NULL::boolean),
        ('EXAM', CASE WHEN pl.exam THEN ceil(pl.students_count * 0.33)::integer ELSE 0 END, NULL::boolean),
        ('CONS', CASE WHEN pl.exam THEN 2 ELSE 0 END, NULL::boolean),
        ('CW',   CASE WHEN pl.coursework THEN pl.students_count * 3 ELSE 0 END, NULL::boolean)
    ) AS x(code, hours, split)
    JOIN lesson_type lt ON lt.code = x.code
    WHERE x.hours > 0
    ORDER BY pl.semester_id, pl.group_id, d.id, lt.id;

    PERFORM seed.log('curriculum', format('рядків навчального плану: %s', (SELECT count(*) FROM curriculum_item)));
END;
$$;

-- ---------------------------------------------------------------------
-- Аудиторний фонд під пікове тижневе навантаження з запасом
-- (1 аудиторія = 30 клітинок × 2 тижні = 60 "півслотів" на тиждень)
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_rooms()
LANGUAGE plpgsql AS $$
DECLARE
    r       record;
    v_n     integer;
    v_cap   integer;
    v_bld   integer;
    v_seq   integer[] := ARRAY[0, 0, 0];
    v_util  constant numeric := 0.55;
BEGIN
    FOR r IN
        WITH demand AS (
            SELECT ci.semester_id,
                   coalesce(CASE WHEN lt.uses_profile_room THEN d.profile_room_type_id END,
                            (SELECT x.room_type_id FROM lesson_type_room_type x
                             WHERE x.lesson_type_id = lt.id ORDER BY x.priority LIMIT 1)) AS room_type_id,
                   ci.by_subgroups AS small,
                   (ci.hours / 16) * CASE WHEN ci.by_subgroups THEN 2 ELSE 1 END AS cells
            FROM curriculum_item ci
            JOIN lesson_type lt ON lt.id = ci.lesson_type_id AND lt.is_scheduled
            JOIN discipline d   ON d.id = ci.discipline_id
        ), per_semester AS (
            SELECT semester_id, room_type_id, small, sum(cells) AS cells
            FROM demand
            GROUP BY semester_id, room_type_id, small
        )
        SELECT rt.code, p.small, max(p.cells) AS cells
        FROM per_semester p
        JOIN room_type rt ON rt.id = p.room_type_id
        GROUP BY rt.code, p.small
        ORDER BY rt.code, p.small
    LOOP
        v_n := ceil(r.cells / (60 * v_util))::integer + 1;
        FOR i IN 1 .. v_n LOOP
            v_cap := CASE r.code
                         WHEN 'CLASS'    THEN CASE WHEN r.small THEN 16 + 2 * floor(random() * 3)::integer
                                                   ELSE 32 + 2 * floor(random() * 3)::integer END
                         WHEN 'COMPUTER' THEN CASE WHEN r.small THEN 16 ELSE 30 END
                         WHEN 'LAB'      THEN CASE WHEN r.small THEN 16 ELSE 30 END
                         WHEN 'GYM'      THEN 60
                         ELSE 60 END;
            v_bld := CASE r.code WHEN 'GYM' THEN 3 WHEN 'COMPUTER' THEN 2 WHEN 'LAB' THEN 2 ELSE 1 END;
            v_seq[v_bld] := v_seq[v_bld] + 1;
            INSERT INTO classroom (building, room_no, room_type_id, capacity, title)
            VALUES (v_bld,
                    CASE WHEN v_bld = 3 THEN v_seq[v_bld]::text
                         ELSE ((1 + (v_seq[v_bld] - 1) / 25) * 100 + 1 + (v_seq[v_bld] - 1) % 25)::text END,
                    (SELECT id FROM room_type WHERE code = r.code),
                    v_cap,
                    CASE r.code WHEN 'COMPUTER' THEN 'Комп''ютерний клас'
                                WHEN 'LAB'      THEN 'Лабораторія'
                                WHEN 'GYM'      THEN 'Спортивна зала' END);
        END LOOP;
    END LOOP;

    -- Лекційні аудиторії (резерв для лекцій, коли кабінети зайняті)
    v_n := greatest(2, ceil((SELECT count(*) FROM study_group) / 60.0)::integer);
    FOR i IN 1 .. v_n LOOP
        v_seq[1] := v_seq[1] + 1;
        INSERT INTO classroom (building, room_no, room_type_id, capacity, title)
        VALUES (1, ((1 + (v_seq[1] - 1) / 25) * 100 + 1 + (v_seq[1] - 1) % 25)::text,
                (SELECT id FROM room_type WHERE code = 'LECTURE'),
                (ARRAY[60, 90, 120])[1 + floor(random() * 3)::integer],
                'Лекційна аудиторія');
    END LOOP;

    PERFORM seed.log('rooms', format('аудиторій: %s', (SELECT count(*) FROM classroom)));
END;
$$;

-- ---------------------------------------------------------------------
-- Викладачі: склад комісій під пікове навантаження + плинність кадрів
-- ---------------------------------------------------------------------
CREATE FUNCTION seed.new_teacher(p_commission_id integer, p_hired_on date)
RETURNS integer LANGUAGE plpgsql AS $$
DECLARE
    v_female  boolean := random() < 0.62;
    v_r       double precision := random();
    v_last    text;
    v_first   text;
    v_patr    text;
    v_id      integer;
BEGIN
    SELECT CASE WHEN v_female THEN f ELSE m END INTO v_last FROM seed.surname ORDER BY random() LIMIT 1;
    IF v_female THEN
        SELECT name INTO v_first FROM seed.female_name ORDER BY random() LIMIT 1;
        SELECT patr_f INTO v_patr FROM seed.male_name ORDER BY random() LIMIT 1;
    ELSE
        SELECT name INTO v_first FROM seed.male_name ORDER BY random() LIMIT 1;
        SELECT patr_m INTO v_patr FROM seed.male_name ORDER BY random() LIMIT 1;
    END IF;

    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on)
    VALUES (v_last, v_first, v_patr, p_commission_id,
            (SELECT id FROM staff_position WHERE name = 'Викладач'),
            CASE WHEN v_r < 0.10 THEN 0.50 WHEN v_r < 0.25 THEN 1.50 ELSE 1.00 END,
            p_hired_on)
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

CREATE PROCEDURE seed.gen_teachers(p_first integer, p_last integer)
LANGUAGE plpgsql AS $$
DECLARE
    c    record;
    t    record;
    v_n  integer;
BEGIN
    FOR c IN
        SELECT x.commission_id, max(x.hours) AS peak
        FROM (SELECT s.academic_year_id, d.commission_id,
                     sum(ci.hours * CASE WHEN ci.by_subgroups THEN 2 ELSE 1 END) AS hours
              FROM curriculum_item ci
              JOIN semester s   ON s.id = ci.semester_id
              JOIN discipline d ON d.id = ci.discipline_id
              GROUP BY s.academic_year_id, d.commission_id) AS x
        GROUP BY x.commission_id
        ORDER BY x.commission_id
    LOOP
        -- середня "місткість" викладача ≈ 760 год (з урахуванням ставок 0,5 / 1,0 / 1,5) + резерв
        v_n := ceil(c.peak / 760.0)::integer + 1;
        FOR i IN 1 .. v_n LOOP
            PERFORM seed.new_teacher(c.commission_id, make_date(p_first - 1 - floor(random() * 28)::integer, 8, 25));
        END LOOP;

        -- щороку ~5 % звільняються після завершення навчального року, на їхнє місце приймають нових
        FOR y IN p_first + 1 .. p_last LOOP
            FOR t IN
                SELECT id FROM teacher
                WHERE commission_id = c.commission_id AND dismissed_on IS NULL AND hired_on < make_date(y, 6, 30)
                ORDER BY id
            LOOP
                IF random() < 0.05 THEN
                    UPDATE teacher SET dismissed_on = make_date(y, 6, 30) WHERE id = t.id;
                    PERFORM seed.new_teacher(c.commission_id, make_date(y, 8, 25));
                END IF;
            END LOOP;
        END LOOP;
    END LOOP;

    PERFORM seed.log('teachers', format('викладачів: %s (працюють зараз: %s)',
                                     (SELECT count(*) FROM teacher),
                                     (SELECT count(*) FROM teacher WHERE dismissed_on IS NULL)));
END;
$$;

-- ---------------------------------------------------------------------
-- Розподіл педнавантаження на навчальний рік.
-- Пакет = усі види робіт однієї дисципліни для групи в семестрі (лекції,
-- практичні, лабораторні, екзамен, консультація, курсова) — їх зазвичай
-- веде один викладач. Жадібно: найбільші пакети — найменш завантаженим.
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_workload(p_year integer)
LANGUAGE plpgsql AS $$
DECLARE
    v_year_id     smallint;
    v_start       date;
    v_end         date;
    v_hard        integer := (SELECT hard_limit_hours FROM policy);
    c             record;
    b             record;
    v_ids         integer[];
    v_caps        integer[];
    v_load        integer[];
    v_n           integer;
    v_best        integer;
    v_second      integer;
    v_rem         integer;
    v_best_rem    integer;
    a_item        integer[]  := '{}';
    a_sub         smallint[] := '{}';
    a_teacher     integer[]  := '{}';
    a_hours       smallint[] := '{}';
    v_unassigned  integer := 0;
BEGIN
    SELECT id, starts_on, ends_on INTO v_year_id, v_start, v_end FROM academic_year WHERE start_year = p_year;

    FOR c IN SELECT id FROM cycle_commission ORDER BY id LOOP
        SELECT array_agg(x.id ORDER BY x.id), array_agg(x.cap ORDER BY x.id)
        INTO v_ids, v_caps
        FROM (SELECT id, least(1060, round(rate * 720 * (1 + random() * 0.08)))::integer AS cap
              FROM teacher
              WHERE commission_id = c.id
                AND hired_on <= v_start
                AND (dismissed_on IS NULL OR dismissed_on >= v_end)) AS x;
        v_n := coalesce(array_length(v_ids, 1), 0);
        CONTINUE WHEN v_n = 0;
        v_load := array_fill(0, ARRAY[v_n]);

        FOR b IN
            SELECT array_agg(ci.id ORDER BY ci.id)           AS items,
                   array_agg(ci.hours ORDER BY ci.id)        AS hours,
                   array_agg(ci.by_subgroups ORDER BY ci.id) AS split,
                   sum(ci.hours * CASE WHEN ci.by_subgroups THEN 2 ELSE 1 END)::integer AS total,
                   sum(CASE WHEN ci.by_subgroups THEN ci.hours ELSE 0 END)::integer      AS split_hours
            FROM curriculum_item ci
            JOIN semester s   ON s.id = ci.semester_id
            JOIN discipline d ON d.id = ci.discipline_id
            WHERE s.academic_year_id = v_year_id
              AND d.commission_id = c.id
            GROUP BY ci.group_id, ci.semester_id, ci.discipline_id
            ORDER BY total DESC, min(ci.id)
        LOOP
            -- викладач з найбільшим запасом до своєї "місткості", якщо не перевищує граничні 1080 год
            v_best := 0;
            v_best_rem := -2147483647;
            FOR i IN 1 .. v_n LOOP
                v_rem := v_caps[i] - v_load[i];
                IF v_load[i] + b.total <= v_hard AND v_rem > v_best_rem THEN
                    v_best := i;
                    v_best_rem := v_rem;
                END IF;
            END LOOP;
            IF v_best = 0 THEN
                v_unassigned := v_unassigned + 1;
                CONTINUE;
            END IF;

            -- заняття по підгрупах: у ~30 % випадків друга підгрупа — в іншого викладача
            v_second := v_best;
            IF b.split_hours > 0 AND random() < 0.3 THEN
                v_best_rem := -2147483647;
                FOR i IN 1 .. v_n LOOP
                    v_rem := v_caps[i] - v_load[i];
                    IF i <> v_best AND v_load[i] + b.split_hours <= v_hard AND v_rem > v_best_rem THEN
                        v_second := i;
                        v_best_rem := v_rem;
                    END IF;
                END LOOP;
            END IF;

            FOR j IN 1 .. array_length(b.items, 1) LOOP
                IF b.split[j] THEN
                    a_item := a_item || b.items[j];  a_sub := a_sub || 1::smallint;
                    a_teacher := a_teacher || v_ids[v_best];  a_hours := a_hours || b.hours[j];
                    a_item := a_item || b.items[j];  a_sub := a_sub || 2::smallint;
                    a_teacher := a_teacher || v_ids[v_second];  a_hours := a_hours || b.hours[j];
                    v_load[v_best]   := v_load[v_best] + b.hours[j];
                    v_load[v_second] := v_load[v_second] + b.hours[j];
                ELSE
                    a_item := a_item || b.items[j];  a_sub := a_sub || NULL::smallint;
                    a_teacher := a_teacher || v_ids[v_best];  a_hours := a_hours || b.hours[j];
                    v_load[v_best] := v_load[v_best] + b.hours[j];
                END IF;
            END LOOP;
        END LOOP;
    END LOOP;

    -- Попередження тригера про перевищення норми ставки не засмічують вивід генератора
    PERFORM set_config('client_min_messages', 'error', true);
    INSERT INTO workload_assignment (curriculum_item_id, subgroup_no, teacher_id, hours)
    SELECT * FROM unnest(a_item, a_sub, a_teacher, a_hours);
    PERFORM set_config('client_min_messages', 'notice', true);

    PERFORM seed.log(format('workload %s/%s', p_year, p_year + 1),
                  format('закріплень: %s, нерозподілених пакетів: %s', coalesce(array_length(a_item, 1), 0), v_unassigned));
END;
$$;

-- ---------------------------------------------------------------------
-- Складання розкладу семестру: жадібний алгоритм на бітових масках.
-- Клітинка c = (день − 1) · 6 + (пара − 1), Пн–Пт × 6 пар = 30 біт.
-- Зайнятість зберігається "доріжками": група — 4 (тиждень × підгрупа),
-- викладач і аудиторія — по 2 (чисельник / знаменник). Це в точності
-- модель обмежень EXCLUDE, тож вставка слотів не порушує жодного з них.
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_schedule(p_semester_id integer)
LANGUAGE plpgsql AS $$
DECLARE
    v_max_pairs  integer := (SELECT max_pairs_per_day FROM policy);
    v_pc         integer[];
    g_busy       integer[];
    t_busy       integer[];
    r_busy       integer[];
    v_shift      integer[];
    v_room_id    smallint[];
    v_ng         integer;
    v_nt         integer;
    v_nr         integer;
    u            record;
    v_day        integer;
    v_pair       integer;
    v_bit        integer;
    v_dshift     integer;
    v_wlo        integer;
    v_whi        integer;
    v_slo        integer;
    v_shi        integer;
    v_lane       integer;
    v_ok         boolean;
    v_chosen     integer;
    a_w          integer[]   := '{}';
    a_day        smallint[]  := '{}';
    a_pair       smallint[]  := '{}';
    a_weeks      int4range[] := '{}';
    a_room       smallint[]  := '{}';
    v_failed     integer := 0;
    v_label      text;
BEGIN
    -- кількість одиничних бітів для 6-бітних значень (пари одного дня)
    v_pc := ARRAY(SELECT length(replace(v::bit(6)::text, '0', '')) FROM generate_series(0, 63) AS v ORDER BY v);

    PERFORM set_config('client_min_messages', 'warning', true);
    DROP TABLE IF EXISTS tmp_g, tmp_t, tmp_r, tmp_u;
    PERFORM set_config('client_min_messages', 'notice', true);
    CREATE TEMP TABLE tmp_g AS
        SELECT row_number() OVER (ORDER BY g.id)::integer AS gi, g.id AS group_id
        FROM study_group g
        WHERE EXISTS (SELECT 1 FROM workload_assignment w WHERE w.group_id = g.id AND w.semester_id = p_semester_id);
    CREATE TEMP TABLE tmp_t AS
        SELECT row_number() OVER (ORDER BY t.id)::integer AS ti, t.id AS teacher_id
        FROM teacher t
        WHERE EXISTS (SELECT 1 FROM workload_assignment w WHERE w.teacher_id = t.id AND w.semester_id = p_semester_id);
    CREATE TEMP TABLE tmp_r AS
        SELECT row_number() OVER (ORDER BY r.id)::integer AS ri, r.id AS classroom_id, r.room_type_id, r.capacity
        FROM classroom r;

    SELECT count(*) INTO v_ng FROM tmp_g;
    SELECT count(*) INTO v_nt FROM tmp_t;
    SELECT count(*), array_agg(classroom_id ORDER BY ri) INTO v_nr, v_room_id FROM tmp_r;
    IF v_ng = 0 THEN
        RETURN;
    END IF;

    g_busy  := array_fill(0, ARRAY[v_ng * 4]);
    t_busy  := array_fill(0, ARRAY[v_nt * 2]);
    r_busy  := array_fill(0, ARRAY[v_nr * 2]);
    -- дві "зміни": непарні групи починають з 2-ї пари, парні — з 1-ї
    v_shift := ARRAY(SELECT 1 + gi % 2 FROM tmp_g ORDER BY gi);

    -- Одиниці розміщення: W — щотижнева пара (32 год), H — чисельник або знаменник (16 год)
    CREATE TEMP TABLE tmp_u AS
    WITH wl AS (
        SELECT w.id AS workload_id, w.teacher_id, w.group_id, coalesce(w.subgroup_no, 0) AS sub, w.hours,
               ci.lesson_type_id, ci.discipline_id,
               coalesce(sg.students_count, g.students_count) AS need
        FROM workload_assignment w
        JOIN curriculum_item ci ON ci.id = w.curriculum_item_id
        JOIN lesson_type lt     ON lt.id = ci.lesson_type_id AND lt.is_scheduled
        JOIN study_group g      ON g.id = w.group_id
        LEFT JOIN subgroup sg   ON sg.group_id = w.group_id AND sg.subgroup_no = w.subgroup_no
        WHERE w.semester_id = p_semester_id
    ), req AS (
        SELECT DISTINCT lesson_type_id, discipline_id, need FROM wl
    ), cand AS (
        SELECT q.lesson_type_id, q.discipline_id, q.need,
               array_agg(r.ri ORDER BY coalesce(x.priority, 1), r.capacity, r.ri) AS rooms
        FROM req q
        JOIN tmp_r r ON r.capacity >= q.need
                    AND fn_room_fits(q.lesson_type_id, q.discipline_id, r.room_type_id)
        LEFT JOIN lesson_type_room_type x ON x.lesson_type_id = q.lesson_type_id AND x.room_type_id = r.room_type_id
        GROUP BY q.lesson_type_id, q.discipline_id, q.need
    )
    SELECT wl.workload_id, g.gi, t.ti, wl.sub, un.kind, c.rooms,
           coalesce(cardinality(c.rooms), 0) AS n_rooms, random() AS rnd
    FROM wl
    JOIN tmp_g g ON g.group_id = wl.group_id
    JOIN tmp_t t ON t.teacher_id = wl.teacher_id
    LEFT JOIN cand c ON c.lesson_type_id = wl.lesson_type_id
                    AND c.discipline_id = wl.discipline_id
                    AND c.need = wl.need
    CROSS JOIN LATERAL (
        SELECT 'W'::text AS kind FROM generate_series(1, wl.hours / 32)
        UNION ALL
        SELECT 'H'::text WHERE wl.hours % 32 >= 16
    ) AS un;
    ANALYZE tmp_u;

    -- Спершу найдефіцитніші ресурси (мало придатних аудиторій), щотижневі перед піврічними
    FOR u IN SELECT * FROM tmp_u ORDER BY n_rooms, kind DESC, rnd LOOP
        v_chosen := NULL;
        IF u.n_rooms > 0 THEN
            v_slo := CASE u.sub WHEN 0 THEN 1 ELSE u.sub END;
            v_shi := CASE u.sub WHEN 0 THEN 2 ELSE u.sub END;

            <<cells>>
            FOR k IN 0 .. 29 LOOP
                -- обхід: спочатку перша пара зміни в усі дні, потім друга… (компактні дні без "вікон")
                v_pair := v_shift[u.gi] + k / 5;
                CONTINUE WHEN v_pair > 6;
                v_day    := (k + u.gi) % 5 + 1;
                v_bit    := 1 << ((v_day - 1) * 6 + (v_pair - 1));
                v_dshift := (v_day - 1) * 6;

                FOR wopt IN 1 .. CASE WHEN u.kind = 'W' THEN 1 ELSE 2 END LOOP
                    IF u.kind = 'W' THEN
                        v_wlo := 1; v_whi := 2;
                    ELSE
                        v_wlo := wopt; v_whi := wopt;
                    END IF;

                    -- група: клітинка вільна і пар у цей день < ліміту (для кожної доріжки)
                    v_ok := true;
                    FOR w IN v_wlo .. v_whi LOOP
                        FOR s IN v_slo .. v_shi LOOP
                            v_lane := g_busy[(u.gi - 1) * 4 + (w - 1) * 2 + s];
                            IF (v_lane & v_bit) <> 0 OR v_pc[((v_lane >> v_dshift) & 63) + 1] >= v_max_pairs THEN
                                v_ok := false;
                            END IF;
                        END LOOP;
                    END LOOP;
                    CONTINUE WHEN NOT v_ok;

                    -- викладач
                    FOR w IN v_wlo .. v_whi LOOP
                        IF (t_busy[(u.ti - 1) * 2 + w] & v_bit) <> 0 THEN
                            v_ok := false;
                        END IF;
                    END LOOP;
                    CONTINUE WHEN NOT v_ok;

                    -- аудиторія (кандидати впорядковані: пріоритет типу, найменша достатня місткість)
                    FOREACH v_lane IN ARRAY u.rooms LOOP
                        IF (r_busy[(v_lane - 1) * 2 + v_wlo] & v_bit) = 0
                           AND (r_busy[(v_lane - 1) * 2 + v_whi] & v_bit) = 0 THEN
                            v_chosen := v_lane;
                            EXIT;
                        END IF;
                    END LOOP;

                    IF v_chosen IS NOT NULL THEN
                        FOR w IN v_wlo .. v_whi LOOP
                            FOR s IN v_slo .. v_shi LOOP
                                g_busy[(u.gi - 1) * 4 + (w - 1) * 2 + s] := g_busy[(u.gi - 1) * 4 + (w - 1) * 2 + s] | v_bit;
                            END LOOP;
                            t_busy[(u.ti - 1) * 2 + w]     := t_busy[(u.ti - 1) * 2 + w] | v_bit;
                            r_busy[(v_chosen - 1) * 2 + w] := r_busy[(v_chosen - 1) * 2 + w] | v_bit;
                        END LOOP;
                        a_w     := a_w || u.workload_id;
                        a_day   := a_day || v_day::smallint;
                        a_pair  := a_pair || v_pair::smallint;
                        a_weeks := a_weeks || int4range(v_wlo, v_whi + 1);
                        a_room  := a_room || v_room_id[v_chosen];
                        EXIT cells;
                    END IF;
                END LOOP;
            END LOOP;
        END IF;

        IF v_chosen IS NULL THEN
            v_failed := v_failed + 1;
        END IF;
    END LOOP;

    INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
    SELECT * FROM unnest(a_w, a_day, a_pair, a_weeks, a_room);
    -- Autovacuum не бачить незафіксованих рядків: без явного ANALYZE наступні запити
    -- (пошук замінювачів, перевірки тригерів) плануються за застарілою статистикою.
    ANALYZE schedule_slot;

    SELECT y.name || ', семестр ' || s.term INTO v_label
    FROM semester s JOIN academic_year y ON y.id = s.academic_year_id WHERE s.id = p_semester_id;
    PERFORM seed.log('schedule ' || v_label,
                  format('слотів: %s, не розміщено одиниць: %s (груп %s, викладачів %s, аудиторій %s)',
                         coalesce(array_length(a_w, 1), 0), v_failed, v_ng, v_nt, v_nr));
END;
$$;

-- ---------------------------------------------------------------------
-- Журнал занять семестру: минулі — проведено (≈93 %), скасовано (≈3 %),
-- заміна (≈4 %, якщо знайшовся вільний викладач тієї ж комісії);
-- майбутні — заплановано.
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_occurrences(p_semester_id integer, p_as_of date)
LANGUAGE plpgsql AS $$
DECLARE
    v_rows      bigint;
    v_replaced  bigint;
BEGIN
    PERFORM set_config('client_min_messages', 'warning', true);
    DROP TABLE IF EXISTS tmp_occ;
    PERFORM set_config('client_min_messages', 'notice', true);
    CREATE TEMP TABLE tmp_occ AS
    SELECT s.id AS slot_id,
           sem.starts_on + 7 * (w.week_no - 1) + (s.day_of_week - 1) AS lesson_date,
           s.day_of_week,
           s.pair_no,
           w.parity::integer AS parity,
           s.teacher_id,
           d.commission_id,
           random()              AS rnd,
           NULL::integer         AS substitute,
           NULL::lesson_status   AS status
    FROM schedule_slot s
    JOIN semester sem           ON sem.id = s.semester_id
    JOIN study_week w           ON w.semester_id = s.semester_id
                               AND w.is_teaching
                               AND s.weeks @> w.parity::integer
    JOIN workload_assignment wa ON wa.id = s.workload_id
    JOIN curriculum_item ci     ON ci.id = wa.curriculum_item_id
    JOIN discipline d           ON d.id = ci.discipline_id
    WHERE s.semester_id = p_semester_id;

    UPDATE tmp_occ SET status = CASE
        WHEN lesson_date >= p_as_of THEN 'planned'::lesson_status
        WHEN rnd < 0.03 THEN 'cancelled'
        WHEN rnd < 0.07 THEN 'replaced'
        ELSE 'conducted'
    END;
    -- Тимчасові таблиці autovacuum не аналізує: без статистики планувальник
    -- обирає вкладені цикли для пошуку замінювачів і час росте з кожним семестром.
    ANALYZE tmp_occ;

    -- Замінювач: працює на дату заняття, з тієї ж комісії, без власної пари в цей час;
    -- одна людина — не більше однієї заміни на дату й пару.
    -- Зайнятість викладачів семестру: (викладач, день, пара, парність тижня)
    PERFORM set_config('client_min_messages', 'warning', true);
    DROP TABLE IF EXISTS tmp_busy;
    PERFORM set_config('client_min_messages', 'notice', true);
    CREATE TEMP TABLE tmp_busy AS
    SELECT DISTINCT s.teacher_id, s.day_of_week, s.pair_no, wk AS parity
    FROM schedule_slot s
    CROSS JOIN generate_series(lower(s.weeks), upper(s.weeks) - 1) AS wk
    WHERE s.semester_id = p_semester_id;
    ANALYZE tmp_busy;

    WITH cand AS (
        SELECT o.slot_id, o.lesson_date, o.pair_no, t.id AS sub_id,
               row_number() OVER (PARTITION BY o.slot_id, o.lesson_date ORDER BY random()) AS rn
        FROM tmp_occ o
        JOIN teacher t ON t.commission_id = o.commission_id
                      AND t.id <> o.teacher_id
                      AND t.hired_on <= o.lesson_date
                      AND (t.dismissed_on IS NULL OR t.dismissed_on >= o.lesson_date)
        WHERE o.status = 'replaced'
          AND NOT EXISTS (SELECT 1
                          FROM tmp_busy b
                          WHERE b.teacher_id = t.id
                            AND b.day_of_week = o.day_of_week
                            AND b.pair_no = o.pair_no
                            AND b.parity = o.parity)
    ), dedup AS (
        SELECT DISTINCT ON (sub_id, lesson_date, pair_no) slot_id, lesson_date, sub_id
        FROM cand
        WHERE rn = 1
        ORDER BY sub_id, lesson_date, pair_no, slot_id
    )
    UPDATE tmp_occ o SET substitute = d.sub_id
    FROM dedup d
    WHERE d.slot_id = o.slot_id AND d.lesson_date = o.lesson_date;

    UPDATE tmp_occ SET status = 'conducted' WHERE status = 'replaced' AND substitute IS NULL;

    -- Вставка в порядку дат: фізичний порядок таблиці корелює з lesson_date
    INSERT INTO lesson_occurrence (slot_id, lesson_date, status, substitute_teacher_id, cancel_reason)
    SELECT slot_id, lesson_date, status, substitute,
           CASE WHEN status = 'cancelled' THEN
               (ARRAY['Хвороба викладача', 'Службове відрядження викладача', 'Методичний день',
                      'Перенесено за розпорядженням навчальної частини', 'Виробнича практика групи'])[1 + floor(random() * 5)::integer]
           END
    FROM tmp_occ
    ORDER BY lesson_date, pair_no, slot_id;
    GET DIAGNOSTICS v_rows = ROW_COUNT;
    ANALYZE lesson_occurrence;

    SELECT count(*) INTO v_replaced FROM tmp_occ WHERE status = 'replaced';
    PERFORM seed.log('occurrences', format('семестр %s: занять %s, замін %s', p_semester_id, v_rows, v_replaced));
END;
$$;

-- ---------------------------------------------------------------------
-- Завершення: категорії за стажем, голови комісій, посади, куратори
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.gen_finalize(p_as_of date)
LANGUAGE plpgsql AS $$
BEGIN
    UPDATE teacher t
    SET category = CASE WHEN x.experience < 3  THEN 'specialist'::qualification_category
                        WHEN x.experience < 6  THEN 'second'
                        WHEN x.experience < 10 THEN 'first'
                        ELSE 'higher' END
    FROM (SELECT id,
                 extract(year FROM age(least(coalesce(dismissed_on, p_as_of), p_as_of), hired_on))::integer AS experience
          FROM teacher) AS x
    WHERE x.id = t.id;

    -- Голова комісії — найдосвідченіший чинний викладач комісії
    UPDATE cycle_commission c
    SET head_teacher_id = (SELECT t.id FROM teacher t
                           WHERE t.commission_id = c.id AND t.dismissed_on IS NULL
                           ORDER BY t.hired_on, t.id
                           LIMIT 1);

    UPDATE teacher SET position_id = (SELECT id FROM staff_position WHERE name = 'Завідувач відділення')
    WHERE id IN (SELECT t.id FROM teacher t
                 WHERE t.dismissed_on IS NULL AND t.category = 'higher'
                   AND t.id NOT IN (SELECT head_teacher_id FROM cycle_commission WHERE head_teacher_id IS NOT NULL)
                 ORDER BY t.id
                 LIMIT 4);
    UPDATE teacher SET position_id = (SELECT id FROM staff_position WHERE name = 'Методист')
    WHERE id = (SELECT t.id FROM teacher t JOIN staff_position p ON p.id = t.position_id
                WHERE p.name = 'Викладач' AND t.dismissed_on IS NULL AND t.category = 'first'
                ORDER BY t.id LIMIT 1);
    UPDATE teacher SET position_id = (SELECT id FROM staff_position WHERE name = 'Заступник директора з навчальної роботи')
    WHERE id = (SELECT t.id FROM teacher t JOIN staff_position p ON p.id = t.position_id
                WHERE p.name = 'Викладач' AND t.dismissed_on IS NULL AND t.category = 'higher'
                ORDER BY t.hired_on, t.id LIMIT 1);

    -- Куратор групи — викладач профільної комісії, що працював на момент набору
    UPDATE study_group g
    SET curator_teacher_id = (
        SELECT t.id
        FROM teacher t
        JOIN cycle_commission cc    ON cc.id = t.commission_id
        JOIN seed.specialty_info si ON si.commission = cc.name
        JOIN specialty sp           ON sp.code = si.specialty_code
        WHERE sp.id = g.specialty_id
          AND t.hired_on <= make_date(g.admission_year, 9, 1)
          AND (t.dismissed_on IS NULL OR t.dismissed_on >= make_date(g.admission_year, 9, 1))
        ORDER BY random()
        LIMIT 1);

    -- Журнал змін фіксує дії користувачів; початкове наповнення до нього не належить
    TRUNCATE change_log;

    PERFORM seed.log('finalize', 'категорії, голови комісій, посади, куратори');
END;
$$;

-- ---------------------------------------------------------------------
-- Особи: контакти викладачів і контингент студентів (синтетичні дані; домен пошти — зарезервований
-- .example, номери — випадкові). Студентів у групі рівно students_count, підгрупи — навпіл, як у subgroup.
-- ---------------------------------------------------------------------
CREATE FUNCTION seed.translit(p text) RETURNS text LANGUAGE sql IMMUTABLE AS $$
    SELECT regexp_replace(
               translate(
                   replace(replace(replace(replace(replace(replace(replace(replace(replace(replace(
                       lower(p), 'щ', 'shch'), 'ж', 'zh'), 'х', 'kh'), 'ц', 'ts'), 'ч', 'ch'), 'ш', 'sh'),
                       'є', 'ie'), 'ю', 'iu'), 'я', 'ia'), 'ї', 'i'),
                   'абвгґдеиійклмнопрстуф', 'abvhgdeyiiklmnoprstuf'),
               '[^a-z-]', '', 'g')
$$;

CREATE FUNCTION seed.phone() RETURNS text LANGUAGE sql VOLATILE AS $$
    SELECT '+380' || (ARRAY['50', '66', '67', '68', '73', '93', '95', '96', '97', '98', '99'])[1 + floor(random() * 11)::integer]
           || lpad(floor(random() * 10000000)::integer::text, 7, '0')
$$;

CREATE PROCEDURE seed.gen_people()
LANGUAGE plpgsql AS $$
DECLARE
    v_rooms smallint[] := ARRAY(SELECT id FROM classroom ORDER BY id);
BEGIN
    UPDATE teacher t
    SET email     = seed.translit(t.last_name) || '.' || seed.translit(left(t.first_name, 1)) || t.id || '@tt-college.example',
        phone     = CASE WHEN random() < 0.8 THEN seed.phone() END,
        office_id = CASE WHEN random() < 0.7 THEN v_rooms[1 + floor(random() * array_length(v_rooms, 1))::integer] END;

    WITH dict AS (
        SELECT (SELECT array_agg(m ORDER BY m) FROM seed.surname)        AS sur_m,
               (SELECT array_agg(f ORDER BY m) FROM seed.surname)        AS sur_f,
               (SELECT array_agg(name ORDER BY name) FROM seed.male_name)   AS name_m,
               (SELECT array_agg(name ORDER BY name) FROM seed.female_name) AS name_f,
               (SELECT array_agg(patr_m ORDER BY name) FROM seed.male_name) AS patr_m,
               (SELECT array_agg(patr_f ORDER BY name) FROM seed.male_name) AS patr_f
    ), roster AS (
        SELECT g.id AS group_id, g.admission_year, k,
               CASE WHEN EXISTS (SELECT 1 FROM subgroup sg WHERE sg.group_id = g.id)
                    THEN CASE WHEN k <= ceil(g.students_count / 2.0) THEN 1 ELSE 2 END END AS subgroup_no,
               to_char(g.admission_year % 100, 'FM00') || '-'
                   || lpad(row_number() OVER (PARTITION BY g.admission_year ORDER BY g.id, k)::text, 5, '0') AS record_book_no,
               random() < 0.55 AS female, random() AS r1, random() AS r2, random() AS r3, random() AS r4, random() AS r5
        FROM study_group g
        CROSS JOIN LATERAL generate_series(1, g.students_count) AS k
    ), named AS (
        SELECT r.*,
               CASE WHEN r.female THEN d.sur_f[1 + floor(r.r1 * array_length(d.sur_f, 1))::integer]
                    ELSE d.sur_m[1 + floor(r.r1 * array_length(d.sur_m, 1))::integer] END AS last_name,
               CASE WHEN r.female THEN d.name_f[1 + floor(r.r2 * array_length(d.name_f, 1))::integer]
                    ELSE d.name_m[1 + floor(r.r2 * array_length(d.name_m, 1))::integer] END AS first_name,
               CASE WHEN r.female THEN d.patr_f[1 + floor(r.r3 * array_length(d.patr_f, 1))::integer]
                    ELSE d.patr_m[1 + floor(r.r3 * array_length(d.patr_m, 1))::integer] END AS patronymic
        FROM roster r CROSS JOIN dict d
    )
    INSERT INTO student (group_id, subgroup_no, last_name, first_name, patronymic, record_book_no, birth_date, email, phone)
    SELECT group_id, subgroup_no, last_name, first_name, patronymic, record_book_no,
           make_date(admission_year - 15, 1, 1) + floor(r4 * 365)::integer,
           CASE WHEN r5 < 0.85 THEN seed.translit(last_name) || '.' || seed.translit(left(first_name, 1))
                                    || replace(record_book_no, '-', '') || '@stud.tt-college.example' END,
           CASE WHEN r5 < 0.6 THEN seed.phone() END
    FROM named
    ORDER BY group_id, last_name, first_name;

    PERFORM seed.log('people', format('студентів: %s; викладачів із контактами: %s',
                                   (SELECT count(*) FROM student), (SELECT count(*) FROM teacher WHERE email IS NOT NULL)));
END;
$$;

-- ---------------------------------------------------------------------
-- Точка входу
-- ---------------------------------------------------------------------
CREATE PROCEDURE seed.generate(p_scale text, p_as_of date DEFAULT current_date, p_seed double precision DEFAULT 0.42)
LANGUAGE plpgsql AS $$
DECLARE
    v_first  integer;
    v_last   integer;
    v_per    integer;
    v_sem    integer;
    v_t0     timestamptz := clock_timestamp();
BEGIN
    CASE p_scale
        WHEN 'small' THEN v_first := 2025; v_last := 2026; v_per := 1;
        WHEN 'large' THEN v_first := 2014; v_last := 2026; v_per := 7;
        ELSE RAISE EXCEPTION 'Невідомий режим генерації: % (очікується small | large)', p_scale;
    END CASE;
    IF p_as_of > current_date THEN
        RAISE EXCEPTION 'Дата зрізу p_as_of (%) не може бути в майбутньому', p_as_of;
    END IF;

    PERFORM setseed(p_seed);
    PERFORM seed.log('start', format('scale=%s, роки %s/%s–%s/%s, груп у наборі на спеціальність: %s, зріз: %s',
                                  p_scale, v_first, v_first + 1, v_last, v_last + 1, v_per, p_as_of));

    CALL seed.gen_calendar(v_first, v_last);
    CALL seed.gen_groups(v_first - 3, v_last, v_per);
    COMMIT;

    CALL seed.gen_curriculum(v_first, v_last);
    CALL seed.gen_rooms();
    CALL seed.gen_teachers(v_first, v_last);
    COMMIT;

    FOR y IN v_first .. v_last LOOP
        CALL seed.gen_workload(y);
        FOR v_sem IN
            SELECT s.id FROM semester s JOIN academic_year ay ON ay.id = s.academic_year_id
            WHERE ay.start_year = y ORDER BY s.term
        LOOP
            CALL seed.gen_schedule(v_sem);
            CALL seed.gen_occurrences(v_sem, p_as_of);
        END LOOP;
        COMMIT;
    END LOOP;

    CALL seed.gen_finalize(p_as_of);
    CALL seed.gen_people();
    PERFORM seed.log('done', format('тривалість: %s', date_trunc('second', clock_timestamp() - v_t0)));
    COMMIT;
END;
$$;
