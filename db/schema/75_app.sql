-- =====================================================================
-- 75. Об'єкти для вебзастосунку: облікові записи, автентифікація в БД,
--     пояснення конфліктів розкладу, підбір аудиторій, стан навантаження.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Облікові записи застосунку. Пароль зберігається як bcrypt-хеш (pgcrypto)
-- і перевіряється всередині БД; колонку з хешем не читає жодна роль застосунку
-- (колонкові права — див. 80_security.sql).
-- ---------------------------------------------------------------------
CREATE TYPE app_role AS ENUM ('viewer', 'dispatcher', 'admin');
COMMENT ON TYPE app_role IS 'Роль користувача вебзастосунку (відповідає груповій ролі БД tt_<роль>)';

CREATE TABLE app_user (
    id             integer       GENERATED ALWAYS AS IDENTITY,
    login          text          NOT NULL,
    display_name   nonempty_text NOT NULL,
    role           app_role      NOT NULL DEFAULT 'viewer',
    password_hash  text          NOT NULL,
    is_active      boolean       NOT NULL DEFAULT true,
    created_at     timestamptz   NOT NULL DEFAULT now(),
    last_login_at  timestamptz,
    CONSTRAINT pk_app_user PRIMARY KEY (id),
    CONSTRAINT uq_app_user_login UNIQUE (login),
    CONSTRAINT ck_app_user_login CHECK (login ~ '^[a-z][a-z0-9._-]{2,31}$'),
    CONSTRAINT ck_app_user_hash  CHECK (password_hash ~ '^\$2[abxy]\$')
);
COMMENT ON TABLE  app_user IS 'Користувачі вебзастосунку';
COMMENT ON COLUMN app_user.password_hash IS 'bcrypt (pgcrypto crypt/gen_salt(''bf'')); недоступний для читання ролям застосунку';

-- Автентифікація: повертає користувача лише при правильному паролі; хеш назовні не віддається
CREATE FUNCTION fn_app_login(p_login text, p_password text)
RETURNS TABLE (id integer, login text, display_name text, role text)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
BEGIN
    RETURN QUERY
    WITH u AS (
        UPDATE app_user AS a
        SET last_login_at = now()
        WHERE a.login = lower(btrim(p_login))
          AND a.is_active
          AND a.password_hash = crypt(p_password, a.password_hash)
        RETURNING a.id, a.login, a.display_name::text, a.role::text
    )
    SELECT u.id, u.login, u.display_name, u.role FROM u;
END;
$$;

-- Створення / зміна пароля користувача (лише для адміністратора)
CREATE FUNCTION fn_app_upsert_user(p_login text, p_display_name text, p_role app_role, p_password text)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
DECLARE
    v_id integer;
BEGIN
    IF p_password IS NULL OR length(p_password) < 8 THEN
        RAISE EXCEPTION 'Пароль має містити щонайменше 8 символів'
            USING ERRCODE = 'TT060', CONSTRAINT = 'rule_password_length', TABLE = 'app_user';
    END IF;
    INSERT INTO app_user (login, display_name, role, password_hash)
    VALUES (lower(btrim(p_login)), p_display_name, p_role, crypt(p_password, gen_salt('bf', 10)))
    ON CONFLICT (login) DO UPDATE
        SET display_name  = EXCLUDED.display_name,
            role          = EXCLUDED.role,
            password_hash = EXCLUDED.password_hash
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

-- ---------------------------------------------------------------------
-- Пояснення конфлікту розкладу: з якими слотами і за якою ознакою
-- (викладач / група чи підгрупа / аудиторія) перетнеться слот-кандидат.
-- Використовує ті самі GiST-індекси, що й обмеження EXCLUDE.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_slot_conflicts(p_workload_id integer, p_day integer, p_pair integer,
                                  p_weeks int4range, p_classroom_id integer,
                                  p_exclude_slot_id integer DEFAULT NULL)
RETURNS TABLE (slot_id integer, reasons text[], group_code text, subgroup_no smallint,
               discipline text, lesson_type text, teacher text, classroom text, week_kind text)
LANGUAGE sql STABLE AS $$
    SELECT s.id,
           array_remove(ARRAY[
               CASE WHEN s.teacher_id = w.teacher_id THEN 'викладач' END,
               CASE WHEN s.group_id = w.group_id AND s.subgroups && w.subgroups THEN 'група' END,
               CASE WHEN s.classroom_id = p_classroom_id THEN 'аудиторія' END
           ], NULL),
           t.group_code, t.subgroup_no, t.discipline, t.lesson_type, t.teacher, t.classroom, t.week_kind
    FROM workload_assignment w
    JOIN schedule_slot s ON s.semester_id = w.semester_id
                        AND s.day_of_week = p_day
                        AND s.pair_no = p_pair
                        AND s.weeks && p_weeks
                        AND (s.teacher_id = w.teacher_id
                             OR (s.group_id = w.group_id AND s.subgroups && w.subgroups)
                             OR s.classroom_id = p_classroom_id)
    JOIN v_timetable t ON t.slot_id = s.id
    WHERE w.id = p_workload_id
      AND s.id IS DISTINCT FROM p_exclude_slot_id
    ORDER BY s.id
$$;

-- ---------------------------------------------------------------------
-- Вільні аудиторії, що підходять для навантаження за типом і місткістю,
-- на день / пару / тижні семестру (для форми постановки заняття).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_free_rooms_for(p_workload_id integer, p_day integer, p_pair integer, p_weeks int4range)
RETURNS TABLE (classroom_id smallint, label text, room_type text, capacity smallint)
LANGUAGE sql STABLE AS $$
    SELECT r.id, r.building::text || '-' || r.room_no, rt.name, r.capacity
    FROM workload_assignment w
    JOIN curriculum_item ci ON ci.id = w.curriculum_item_id
    JOIN study_group g      ON g.id = w.group_id
    LEFT JOIN subgroup sg   ON sg.group_id = w.group_id AND sg.subgroup_no = w.subgroup_no
    JOIN classroom r        ON r.capacity >= coalesce(sg.students_count, g.students_count)
                           AND fn_room_fits(ci.lesson_type_id, ci.discipline_id, r.room_type_id)
    JOIN room_type rt       ON rt.id = r.room_type_id
    WHERE w.id = p_workload_id
      AND NOT EXISTS (SELECT 1 FROM schedule_slot s
                      WHERE s.semester_id = w.semester_id
                        AND s.classroom_id = r.id
                        AND s.day_of_week = p_day
                        AND s.pair_no = p_pair
                        AND s.weeks && p_weeks)
    ORDER BY r.capacity, r.building, r.room_no
$$;

-- ---------------------------------------------------------------------
-- Стан навантаження: скільки годин уже стоїть у розкладі і скільки лишилося
-- ---------------------------------------------------------------------
CREATE VIEW v_workload_status AS
SELECT w.id                                  AS workload_id,
       w.semester_id,
       w.group_id,
       w.subgroup_no,
       w.teacher_id,
       t.short_name                          AS teacher,
       ci.id                                 AS curriculum_item_id,
       d.name                                AS discipline,
       lt.code                               AS lesson_type_code,
       lt.name                               AS lesson_type,
       lt.is_scheduled,
       w.hours,
       coalesce(sh.scheduled, 0)             AS scheduled_hours,
       w.hours - coalesce(sh.scheduled, 0)   AS remaining_hours
FROM workload_assignment w
JOIN curriculum_item ci ON ci.id = w.curriculum_item_id
JOIN discipline d       ON d.id = ci.discipline_id
JOIN lesson_type lt     ON lt.id = ci.lesson_type_id
JOIN teacher t          ON t.id = w.teacher_id
LEFT JOIN LATERAL (
    SELECT sum(p.hours_per_pair * fn_teaching_weeks(sl.weeks, tw.odd_weeks, tw.even_weeks))::integer AS scheduled
    FROM schedule_slot sl
    JOIN v_semester_teaching_weeks tw ON tw.semester_id = sl.semester_id
    CROSS JOIN policy p
    WHERE sl.workload_id = w.id
) sh ON true;
COMMENT ON VIEW v_workload_status IS 'Навантаження: години за закріпленням, у розкладі та нерозставлені';
