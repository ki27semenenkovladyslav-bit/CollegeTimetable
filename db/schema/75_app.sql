-- =====================================================================
-- 75. Об'єкти для вебзастосунку: облікові записи, автентифікація в БД,
--     пояснення конфліктів розкладу, підбір аудиторій, стан навантаження.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Облікові записи застосунку. Пароль зберігається як bcrypt-хеш (pgcrypto)
-- і перевіряється всередині БД; колонку з хешем не читає жодна роль застосунку
-- (колонкові права — див. 80_security.sql).
-- Кожній ролі відповідає групова роль БД: viewer → tt_viewer, …, admin → tt_admin.
-- ---------------------------------------------------------------------
CREATE TYPE app_role AS ENUM ('viewer', 'student', 'teacher', 'dispatcher', 'admin');
COMMENT ON TYPE app_role IS 'Роль користувача вебзастосунку (відповідає груповій ролі БД tt_<роль>)';

CREATE TABLE app_user (
    id             integer       GENERATED ALWAYS AS IDENTITY,
    login          text          NOT NULL,
    display_name   nonempty_text NOT NULL,
    role           app_role      NOT NULL DEFAULT 'viewer',
    teacher_id     integer,
    group_id       integer,
    student_id     integer,
    password_hash  text          NOT NULL,
    is_active      boolean       NOT NULL DEFAULT true,
    created_at     timestamptz   NOT NULL DEFAULT now(),
    last_login_at  timestamptz,
    CONSTRAINT pk_app_user PRIMARY KEY (id),
    CONSTRAINT uq_app_user_login UNIQUE (login),
    -- один обліковий запис на викладача (NULL-и не конфліктують)
    CONSTRAINT uq_app_user_teacher UNIQUE (teacher_id),
    CONSTRAINT fk_app_user_teacher FOREIGN KEY (teacher_id) REFERENCES teacher     ON DELETE SET NULL,
    CONSTRAINT fk_app_user_group   FOREIGN KEY (group_id)   REFERENCES study_group ON DELETE SET NULL,
    -- студент — лише зі своєї групи (складений FK); переведення студента в іншу групу переносить
    -- і обліковий запис (ON UPDATE CASCADE), видалення студента знімає лише цю прив'язку
    CONSTRAINT uq_app_user_student UNIQUE (student_id),
    CONSTRAINT fk_app_user_student FOREIGN KEY (student_id, group_id) REFERENCES student (id, group_id)
        ON UPDATE CASCADE ON DELETE SET NULL (student_id),
    CONSTRAINT ck_app_user_login CHECK (login ~ '^[a-z][a-z0-9._-]{2,31}$'),
    CONSTRAINT ck_app_user_hash  CHECK (password_hash ~ '^\$2[abxy]\$'),
    -- прив'язка до особи: викладач → teacher_id, студент → group_id, інші ролі — без прив'язки
    CONSTRAINT ck_app_user_binding CHECK (
        CASE role
            WHEN 'teacher' THEN teacher_id IS NOT NULL AND group_id IS NULL AND student_id IS NULL
            WHEN 'student' THEN group_id IS NOT NULL AND teacher_id IS NULL
            ELSE teacher_id IS NULL AND group_id IS NULL AND student_id IS NULL
        END)
);
CREATE INDEX ix_app_user_group ON app_user (group_id) WHERE group_id IS NOT NULL;
COMMENT ON TABLE  app_user IS 'Користувачі вебзастосунку';
COMMENT ON COLUMN app_user.password_hash IS 'bcrypt (pgcrypto crypt/gen_salt(''bf'')); недоступний для читання ролям застосунку';
COMMENT ON COLUMN app_user.teacher_id IS 'Викладач, від імені якого працює обліковий запис ролі teacher';
COMMENT ON COLUMN app_user.group_id   IS 'Група студента (роль student)';
COMMENT ON COLUMN app_user.student_id IS 'Студент цієї групи, від імені якого працює обліковий запис (необов''язково: профіль, фото)';

-- ON DELETE SET NULL і CHECK ck_app_user_binding узгоджує тригер: обліковий запис, що втратив
-- прив'язку (видалено викладача чи групу), стає «переглядачем» і блокується, а не ламає видалення.
CREATE FUNCTION fn_trg_app_user_unbound() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF (NEW.role = 'teacher' AND OLD.teacher_id IS NOT NULL AND NEW.teacher_id IS NULL)
       OR (NEW.role = 'student' AND OLD.group_id IS NOT NULL AND NEW.group_id IS NULL) THEN
        RAISE WARNING 'Обліковий запис «%» втратив прив''язку до викладача чи групи: роль змінено на «переглядач», вхід заблоковано',
            NEW.login;
        NEW.role      := 'viewer';
        NEW.is_active := false;
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_app_user_unbound
    BEFORE UPDATE OF teacher_id, group_id ON app_user
    FOR EACH ROW EXECUTE FUNCTION fn_trg_app_user_unbound();

-- Має залишитися хоча б один активний адміністратор (зміна ролі, блокування, видалення).
-- Рекомендаційне блокування серіалізує конкурентні зміни: інакше два адміністратори могли б
-- одночасно заблокувати один одного (кожна транзакція бачила б іншого ще активним).
CREATE FUNCTION fn_trg_app_user_last_admin() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF NOT EXISTS (SELECT 1 FROM old_rows WHERE role = 'admin' AND is_active) THEN
        RETURN NULL;
    END IF;
    PERFORM pg_advisory_xact_lock(hashtext('timetable.app_user.admins'));
    IF NOT EXISTS (SELECT 1 FROM app_user WHERE role = 'admin' AND is_active) THEN
        RAISE EXCEPTION 'Має залишитися хоча б один активний адміністратор'
            USING ERRCODE = 'TT061', CONSTRAINT = 'rule_last_admin', TABLE = 'app_user';
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER trg_app_user_last_admin_upd
    AFTER UPDATE ON app_user
    REFERENCING OLD TABLE AS old_rows
    FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_app_user_last_admin();
CREATE TRIGGER trg_app_user_last_admin_del
    AFTER DELETE ON app_user
    REFERENCING OLD TABLE AS old_rows
    FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_app_user_last_admin();

-- Аудит облікових записів (сторінка «Історія змін»): створення, роль, прив'язка, ім'я, блокування,
-- скидання пароля. Хеш пароля в журнал НЕ потрапляє — лише позначка «змінено»; оновлення самого
-- last_login_at (кожен вхід) не аудіюється. SECURITY DEFINER: у change_log пишуть лише тригери.
CREATE FUNCTION fn_trg_app_user_audit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO change_log (table_name, operation, row_id, new_data)
        SELECT TG_TABLE_NAME, TG_OP, n.id, to_jsonb(n) - 'password_hash' - 'last_login_at' - 'created_at'
        FROM new_rows n;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO change_log (table_name, operation, row_id, old_data, new_data)
        SELECT TG_TABLE_NAME, TG_OP, n.id,
               (to_jsonb(o) - 'password_hash' - 'last_login_at' - 'created_at')
                   || CASE WHEN n.password_hash <> o.password_hash THEN '{"password": "•••"}'::jsonb ELSE '{}' END,
               (to_jsonb(n) - 'password_hash' - 'last_login_at' - 'created_at')
                   || CASE WHEN n.password_hash <> o.password_hash THEN '{"password": "змінено"}'::jsonb ELSE '{}' END
        FROM new_rows n
        JOIN old_rows o ON o.id = n.id
        WHERE to_jsonb(n) - 'last_login_at' IS DISTINCT FROM to_jsonb(o) - 'last_login_at';
    ELSE
        INSERT INTO change_log (table_name, operation, row_id, old_data)
        SELECT TG_TABLE_NAME, TG_OP, o.id, to_jsonb(o) - 'password_hash' - 'last_login_at' - 'created_at'
        FROM old_rows o;
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER trg_app_user_audit_ins AFTER INSERT ON app_user
    REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_app_user_audit();
CREATE TRIGGER trg_app_user_audit_upd AFTER UPDATE ON app_user
    REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_app_user_audit();
CREATE TRIGGER trg_app_user_audit_del AFTER DELETE ON app_user
    REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_app_user_audit();

-- Автентифікація: повертає користувача лише при правильному паролі; хеш назовні не віддається
CREATE FUNCTION fn_app_login(p_login text, p_password text)
RETURNS TABLE (id integer, login text, display_name text, role text, teacher_id integer, group_id integer)
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
BEGIN
    RETURN QUERY
    WITH u AS (
        UPDATE app_user AS a
        SET last_login_at = now()
        WHERE a.login = lower(btrim(p_login))
          AND a.is_active
          AND a.password_hash = crypt(p_password, a.password_hash)
        RETURNING a.id, a.login, a.display_name::text, a.role::text, a.teacher_id, a.group_id
    )
    SELECT u.id, u.login, u.display_name, u.role, u.teacher_id, u.group_id FROM u;
END;
$$;

-- Поточний стан облікового запису (перевірка cookie на кожному запиті): роль і прив'язка
-- беруться з БД, тож зміна ролі чи блокування діють одразу, а не після закінчення сесії.
CREATE FUNCTION fn_app_session(p_login text)
RETURNS TABLE (id integer, login text, display_name text, role text, teacher_id integer, group_id integer)
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
    SELECT a.id, a.login, a.display_name::text, a.role::text, a.teacher_id, a.group_id
    FROM app_user a
    WHERE a.login = lower(btrim(p_login)) AND a.is_active
$$;

-- Ідентичність користувача застосунку в транзакції: застосунок на початку кожної транзакції
-- виконує SET LOCAL ROLE tt_<роль> і set_config('timetable.app_user', <логін>, true).
-- Функції повертають прив'язку активного облікового запису відповідної ролі (інакше NULL).
-- Їх використовують політика RLS журналу і представлення v_my_*: навіть якщо код застосунку
-- забуде відфільтрувати дані, БД не віддасть і не змінить чужого.
CREATE FUNCTION fn_app_teacher_id() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
    SELECT a.teacher_id
    FROM app_user a
    WHERE a.login = nullif(current_setting('timetable.app_user', true), '')
      AND a.is_active AND a.role = 'teacher'
$$;

CREATE FUNCTION fn_app_group_id() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
    SELECT a.group_id
    FROM app_user a
    WHERE a.login = nullif(current_setting('timetable.app_user', true), '')
      AND a.is_active AND a.role = 'student'
$$;

CREATE FUNCTION fn_app_student_id() RETURNS integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
    SELECT a.student_id
    FROM app_user a
    WHERE a.login = nullif(current_setting('timetable.app_user', true), '')
      AND a.is_active AND a.role = 'student'
$$;

-- Групи, у яких поточний викладач веде (вів) заняття за розкладом — межа видимості студентів (RLS)
CREATE FUNCTION fn_app_teacher_groups() RETURNS SETOF integer
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
    SELECT DISTINCT sl.group_id
    FROM schedule_slot sl
    WHERE sl.teacher_id = fn_app_teacher_id()
$$;

-- ---------------------------------------------------------------------
-- Самообслуговування: власні контакти й фото викладача або студента.
-- SECURITY DEFINER змінює ЛИШЕ рядок поточної особи (fn_app_teacher_id / fn_app_student_id),
-- тож ролям застосунку не потрібні права UPDATE на teacher чи student.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_app_set_my_contacts(p_email text, p_phone text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
DECLARE
    v_email email_address := lower(nullif(btrim(p_email), ''));
    v_phone phone_ua      := nullif(regexp_replace(coalesce(p_phone, ''), '[\s()-]', '', 'g'), '');
BEGIN
    IF fn_app_teacher_id() IS NOT NULL THEN
        UPDATE teacher SET email = v_email, phone = v_phone WHERE id = fn_app_teacher_id();
    ELSIF fn_app_student_id() IS NOT NULL THEN
        UPDATE student SET email = v_email, phone = v_phone WHERE id = fn_app_student_id();
    ELSE
        RAISE EXCEPTION 'Обліковий запис не прив''язано до викладача чи студента — власних контактів немає'
            USING ERRCODE = 'TT070', CONSTRAINT = 'rule_profile_owner', TABLE = 'app_user';
    END IF;
END;
$$;

CREATE FUNCTION fn_app_set_my_photo(p_content bytea, p_content_type text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
BEGIN
    IF fn_app_teacher_id() IS NOT NULL THEN
        INSERT INTO teacher_photo (teacher_id, content_type, content)
        VALUES (fn_app_teacher_id(), p_content_type, p_content)
        ON CONFLICT (teacher_id) DO UPDATE
            SET content_type = EXCLUDED.content_type, content = EXCLUDED.content, updated_at = now();
    ELSIF fn_app_student_id() IS NOT NULL THEN
        INSERT INTO student_photo (student_id, content_type, content)
        VALUES (fn_app_student_id(), p_content_type, p_content)
        ON CONFLICT (student_id) DO UPDATE
            SET content_type = EXCLUDED.content_type, content = EXCLUDED.content, updated_at = now();
    ELSE
        RAISE EXCEPTION 'Обліковий запис не прив''язано до викладача чи студента — фото немає кому призначити'
            USING ERRCODE = 'TT070', CONSTRAINT = 'rule_profile_owner', TABLE = 'app_user';
    END IF;
END;
$$;

CREATE FUNCTION fn_app_delete_my_photo() RETURNS void
LANGUAGE sql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
    DELETE FROM teacher_photo WHERE teacher_id = fn_app_teacher_id();
    DELETE FROM student_photo WHERE student_id = fn_app_student_id();
$$;

-- Вікно журналу для викладача: найраніша дата заняття, статус якого він ще може змінити
-- (current_date − policy.journal_edit_days; NULL — без обмеження). SECURITY DEFINER: роль
-- tt_teacher не читає таблицю policy, а політика RLS виконується з правами того, хто змінює.
CREATE FUNCTION fn_journal_edit_from() RETURNS date
LANGUAGE sql STABLE SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
    SELECT current_date - p.journal_edit_days FROM policy p
$$;

-- Правило довжини пароля, спільне для функцій керування обліковими записами
CREATE FUNCTION fn_app_check_password(p_password text) RETURNS void
LANGUAGE plpgsql IMMUTABLE AS $$
BEGIN
    IF p_password IS NULL OR length(p_password) < 8 THEN
        RAISE EXCEPTION 'Пароль має містити щонайменше 8 символів'
            USING ERRCODE = 'TT060', CONSTRAINT = 'rule_password_length', TABLE = 'app_user';
    END IF;
END;
$$;

-- Ім'я для показу за замовчуванням: ПІБ викладача або «Студент групи …»
CREATE FUNCTION fn_app_default_name(p_role app_role, p_teacher_id integer, p_group_id integer) RETURNS text
LANGUAGE sql STABLE AS $$
    SELECT CASE p_role
               WHEN 'teacher' THEN (SELECT t.full_name::text FROM teacher t WHERE t.id = p_teacher_id)
               WHEN 'student' THEN (SELECT 'Студент групи ' || gy.group_code
                                    FROM v_group_year gy
                                    JOIN academic_year y ON y.id = gy.academic_year_id
                                    WHERE gy.group_id = p_group_id
                                    ORDER BY (current_date BETWEEN y.starts_on AND y.ends_on) DESC, y.start_year DESC
                                    LIMIT 1)
           END
$$;

-- Створення облікового запису адміністратором (логін зайнятий → 23505 uq_app_user_login)
CREATE FUNCTION fn_app_create_user(p_login text, p_display_name text, p_role app_role, p_password text,
                                   p_teacher_id integer DEFAULT NULL, p_group_id integer DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
DECLARE
    v_id integer;
BEGIN
    PERFORM fn_app_check_password(p_password);
    INSERT INTO app_user (login, display_name, role, password_hash, teacher_id, group_id)
    VALUES (lower(btrim(p_login)),
            coalesce(nullif(btrim(p_display_name), ''), fn_app_default_name(p_role, p_teacher_id, p_group_id),
                     lower(btrim(p_login))),
            p_role, crypt(p_password, gen_salt('bf', 10)), p_teacher_id, p_group_id)
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

-- Створення / оновлення облікового запису (демо-користувачі, скрипти): повторний запуск
-- оновлює роль, прив'язку й пароль і знову активує запис
CREATE FUNCTION fn_app_upsert_user(p_login text, p_display_name text, p_role app_role, p_password text,
                                   p_teacher_id integer DEFAULT NULL, p_group_id integer DEFAULT NULL,
                                   p_student_id integer DEFAULT NULL)
RETURNS integer
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
DECLARE
    v_id integer;
BEGIN
    PERFORM fn_app_check_password(p_password);
    INSERT INTO app_user (login, display_name, role, password_hash, teacher_id, group_id, student_id)
    VALUES (lower(btrim(p_login)),
            coalesce(nullif(btrim(p_display_name), ''), fn_app_default_name(p_role, p_teacher_id, p_group_id),
                     lower(btrim(p_login))),
            p_role, crypt(p_password, gen_salt('bf', 10)), p_teacher_id, p_group_id, p_student_id)
    ON CONFLICT (login) DO UPDATE
        SET display_name  = EXCLUDED.display_name,
            role          = EXCLUDED.role,
            teacher_id    = EXCLUDED.teacher_id,
            group_id      = EXCLUDED.group_id,
            student_id    = EXCLUDED.student_id,
            password_hash = EXCLUDED.password_hash,
            is_active     = true
    RETURNING id INTO v_id;
    RETURN v_id;
END;
$$;

-- Скидання пароля адміністратором (хеш обчислює БД; застосунок його не бачить)
CREATE FUNCTION fn_app_set_password(p_user_id integer, p_password text) RETURNS void
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
BEGIN
    PERFORM fn_app_check_password(p_password);
    UPDATE app_user SET password_hash = crypt(p_password, gen_salt('bf', 10)) WHERE id = p_user_id;
    IF NOT FOUND THEN
        RAISE EXCEPTION 'Обліковий запис % не існує', p_user_id USING ERRCODE = 'P0002';
    END IF;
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

-- ---------------------------------------------------------------------
-- Журнал диспетчера: хто може замінити викладача на цьому занятті —
-- працює на дату, не має власної пари в цей час і не проводить іншу заміну
-- (ті самі умови, що перевіряє тригер TT041 rule_substitute_available).
-- Спершу — викладачі тієї самої циклової комісії.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_substitute_candidates(p_occurrence_id bigint)
RETURNS TABLE (teacher_id integer, short_name text, same_commission boolean)
LANGUAGE sql STABLE AS $$
    SELECT t.id, t.short_name::text, t.commission_id = st.commission_id
    FROM lesson_occurrence o
    JOIN schedule_slot s ON s.id = o.slot_id
    JOIN teacher st      ON st.id = s.teacher_id
    JOIN teacher t       ON t.id <> s.teacher_id
                        AND t.hired_on <= o.lesson_date
                        AND (t.dismissed_on IS NULL OR t.dismissed_on >= o.lesson_date)
    WHERE o.id = p_occurrence_id
      AND NOT EXISTS (SELECT 1
                      FROM schedule_slot s2
                      JOIN lesson_occurrence o2 ON o2.slot_id = s2.id AND o2.lesson_date = o.lesson_date
                      WHERE s2.semester_id = s.semester_id
                        AND s2.teacher_id = t.id
                        AND s2.day_of_week = s.day_of_week
                        AND s2.pair_no = s.pair_no
                        AND o2.status IN ('planned', 'conducted'))
      AND NOT EXISTS (SELECT 1
                      FROM lesson_occurrence o3
                      JOIN schedule_slot s3 ON s3.id = o3.slot_id
                      WHERE o3.substitute_teacher_id = t.id
                        AND o3.lesson_date = o.lesson_date
                        AND s3.pair_no = s.pair_no
                        AND o3.id <> o.id)
    ORDER BY 3 DESC, 2
$$;

-- ---------------------------------------------------------------------
-- «Мої» дані викладача: представлення, відфільтровані за fn_app_teacher_id().
-- Роль tt_teacher читає ЛИШЕ їх — до workload_assignment, v_teacher_load і ставок
-- інших викладачів доступу не має (42501). security_barrier не дає «витекти» рядкам
-- через функції в умовах запиту користувача.
-- ---------------------------------------------------------------------

-- Річне навантаження: норма, розподілено, у розкладі, проведено (власні пари + заміни).
-- Рахується лише для одного викладача через індекси, а не агрегуванням усього журналу.
CREATE VIEW v_my_load WITH (security_barrier) AS
SELECT t.id                                        AS teacher_id,
       t.full_name,
       t.short_name,
       a.academic_year_id,
       y.name                                      AS academic_year,
       t.rate,
       round(t.rate * p.hours_per_rate)::integer   AS norm_hours,
       p.hard_limit_hours,
       a.assigned_hours,
       a.classroom_hours,
       a.other_hours,
       coalesce(tt.timetable_hours, 0)             AS timetable_hours,
       ((coalesce(own.n, 0) + coalesce(sub.n, 0)) * p.hours_per_pair)::integer AS conducted_hours,
       (coalesce(sub.n, 0) * p.hours_per_pair)::integer                         AS substitution_hours,
       round(100.0 * a.assigned_hours / (t.rate * p.hours_per_rate), 1)         AS load_pct,
       CASE WHEN a.assigned_hours > p.hard_limit_hours        THEN 'понад граничне'
            WHEN a.assigned_hours > t.rate * p.hours_per_rate THEN 'перевищення норми'
            ELSE 'у межах норми' END               AS load_status
FROM teacher t
CROSS JOIN policy p
JOIN LATERAL (
    SELECT s.academic_year_id,
           sum(w.hours)::integer                                                 AS assigned_hours,
           coalesce(sum(w.hours) FILTER (WHERE lt.is_scheduled), 0)::integer     AS classroom_hours,
           coalesce(sum(w.hours) FILTER (WHERE NOT lt.is_scheduled), 0)::integer AS other_hours
    FROM workload_assignment w
    JOIN semester s         ON s.id = w.semester_id
    JOIN curriculum_item ci ON ci.id = w.curriculum_item_id
    JOIN lesson_type lt     ON lt.id = ci.lesson_type_id
    WHERE w.teacher_id = t.id
    GROUP BY s.academic_year_id
) a ON true
JOIN academic_year y ON y.id = a.academic_year_id
LEFT JOIN LATERAL (
    SELECT sum(p.hours_per_pair * fn_teaching_weeks(sl.weeks, tw.odd_weeks, tw.even_weeks))::integer AS timetable_hours
    FROM schedule_slot sl
    JOIN semester s                   ON s.id = sl.semester_id
    JOIN v_semester_teaching_weeks tw ON tw.semester_id = sl.semester_id
    WHERE sl.teacher_id = t.id AND s.academic_year_id = a.academic_year_id
) tt ON true
LEFT JOIN LATERAL (
    SELECT count(*) AS n
    FROM schedule_slot sl
    JOIN semester s          ON s.id = sl.semester_id
    JOIN lesson_occurrence o ON o.slot_id = sl.id
    WHERE sl.teacher_id = t.id AND s.academic_year_id = a.academic_year_id AND o.status = 'conducted'
) own ON true
LEFT JOIN LATERAL (
    SELECT count(*) AS n
    FROM lesson_occurrence o
    JOIN schedule_slot sl ON sl.id = o.slot_id
    JOIN semester s       ON s.id = sl.semester_id
    WHERE o.substitute_teacher_id = t.id AND s.academic_year_id = a.academic_year_id
) sub ON true
WHERE t.id = (SELECT fn_app_teacher_id());
COMMENT ON VIEW v_my_load IS 'Навантаження поточного викладача (fn_app_teacher_id) за навчальними роками';

-- Деталізація: кожне закріплення навантаження з годинами в розкладі та проведеними
CREATE VIEW v_my_workload WITH (security_barrier) AS
SELECT ws.workload_id,
       ws.semester_id,
       s.academic_year_id,
       s.term,
       ws.group_id,
       gy.group_code,
       ws.subgroup_no,
       ws.discipline,
       ws.lesson_type_code,
       ws.lesson_type,
       ws.is_scheduled,
       ws.hours,
       ws.scheduled_hours,
       (coalesce(f.n, 0) * p.hours_per_pair)::integer AS conducted_hours
FROM v_workload_status ws
JOIN semester s      ON s.id = ws.semester_id
JOIN v_group_year gy ON gy.group_id = ws.group_id AND gy.academic_year_id = s.academic_year_id
CROSS JOIN policy p
LEFT JOIN LATERAL (
    SELECT count(*) AS n
    FROM schedule_slot sl
    JOIN lesson_occurrence o ON o.slot_id = sl.id
    WHERE sl.workload_id = ws.workload_id AND o.status = 'conducted'
) f ON true
WHERE ws.teacher_id = (SELECT fn_app_teacher_id());
COMMENT ON VIEW v_my_workload IS 'Закріплення навантаження поточного викладача: години, у розкладі, проведено';

-- ---------------------------------------------------------------------
-- «Історія змін» (сторінка адміністратора): журнал аудиту change_log у людиночитаному вигляді.
-- ---------------------------------------------------------------------

-- Різниця двох версій рядка: «поле: було → стало» для змінених полів (у порядку назв полів)
CREATE FUNCTION fn_jsonb_diff(p_old jsonb, p_new jsonb) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
    SELECT string_agg(format('%s: %s → %s', k.key,
                             coalesce(p_old ->> k.key, '∅'), coalesce(p_new ->> k.key, '∅')), '; ' ORDER BY k.key)
    FROM (SELECT jsonb_object_keys(coalesce(p_old, '{}') || coalesce(p_new, '{}')) AS key) k
    WHERE p_old ->> k.key IS DISTINCT FROM p_new ->> k.key   -- JSON null і відсутнє поле — однаково «∅»
$$;
COMMENT ON FUNCTION fn_jsonb_diff(jsonb, jsonb) IS 'Змінені поля двох версій рядка: «поле: було → стало; …»';

-- Предмет запису (що саме змінено) — через поточний розклад / навантаження. Рядок розкладу
-- підтягується LATERAL (… OFFSET 0): «бар'єр» не дає злити v_timetable (10 таблиць) із зовнішнім
-- запитом, тож для сторінки з 50 записів читаються лише потрібні слоти (див. perf: Q8).
-- Якщо слот чи закріплення вже видалено — опис будується зі збереженої версії рядка.
CREATE VIEW v_change_log AS
SELECT c.id,
       c.changed_at,
       c.db_user,
       c.app_user,
       c.table_name,
       CASE c.table_name
           WHEN 'lesson_occurrence'   THEN 'Журнал занять'
           WHEN 'schedule_slot'       THEN 'Розклад'
           WHEN 'workload_assignment' THEN 'Навантаження'
           WHEN 'app_user'            THEN 'Користувачі'
           ELSE c.table_name END                                         AS table_title,
       c.operation,
       CASE c.operation WHEN 'INSERT' THEN 'додано' WHEN 'UPDATE' THEN 'змінено' ELSE 'видалено' END AS operation_name,
       c.row_id,
       CASE c.table_name
           WHEN 'lesson_occurrence' THEN
               to_char((d.data ->> 'lesson_date')::date, 'DD.MM.YYYY')
               || coalesce(' · ' || t.pair_no || '-а пара · ' || t.group_code || ' · ' || t.discipline_short
                           || ' · ' || t.teacher, '')
           WHEN 'schedule_slot' THEN
               coalesce(t.day_name || ', ' || t.pair_no || '-а пара · ' || t.group_code || ' · '
                        || t.discipline_short || ' · ' || t.teacher,
                        fn_day_name((d.data ->> 'day_of_week')::integer) || ', ' || (d.data ->> 'pair_no')
                        || '-а пара · слот #' || c.row_id)
           WHEN 'workload_assignment' THEN
               coalesce(w.teacher || ' · ' || w.discipline || ' · ' || w.lesson_type,
                        'закріплення #' || c.row_id || ' (викладач #' || (d.data ->> 'teacher_id') || ')')
           WHEN 'app_user' THEN
               (d.data ->> 'login') || ' · ' || (d.data ->> 'display_name')
       END                                                               AS subject,
       CASE WHEN c.operation = 'UPDATE' THEN fn_jsonb_diff(c.old_data, c.new_data)
            WHEN c.table_name = 'lesson_occurrence'   THEN 'статус: ' || (d.data ->> 'status')
            WHEN c.table_name = 'schedule_slot'       THEN 'аудиторія ' || coalesce(t.classroom, '#' || (d.data ->> 'classroom_id'))
                                                           || ', тижні ' || (d.data ->> 'weeks')
            WHEN c.table_name = 'workload_assignment' THEN 'годин: ' || (d.data ->> 'hours')
                                                           || coalesce(', підгрупа ' || (d.data ->> 'subgroup_no'), '')
            WHEN c.table_name = 'app_user'            THEN 'роль: ' || (d.data ->> 'role')
                                                           || coalesce(', викладач #' || (d.data ->> 'teacher_id'), '')
                                                           || coalesce(', група #' || (d.data ->> 'group_id'), '')
                                                           || CASE WHEN (d.data ->> 'is_active')::boolean THEN '' ELSE ', заблоковано' END
       END                                                               AS details
FROM change_log c
CROSS JOIN LATERAL (SELECT coalesce(c.new_data, c.old_data) AS data) d
LEFT JOIN LATERAL (
    SELECT vt.day_name, vt.pair_no, vt.group_code, vt.discipline_short, vt.teacher, vt.classroom
    FROM v_timetable vt
    WHERE vt.slot_id = CASE c.table_name
                           WHEN 'lesson_occurrence' THEN (d.data ->> 'slot_id')::integer
                           WHEN 'schedule_slot'     THEN c.row_id::integer
                       END
    OFFSET 0
) t ON true
LEFT JOIN LATERAL (
    SELECT ws.teacher, ws.discipline, ws.lesson_type
    FROM v_workload_status ws
    WHERE c.table_name = 'workload_assignment' AND ws.workload_id = c.row_id
    OFFSET 0
) w ON true;
COMMENT ON VIEW v_change_log IS 'Аудит змін (change_log): хто, коли, що (опис запису) і як змінено (поле: було → стало)';

-- Власний профіль студента (залікова книжка, дата народження, контакти) — лише свій рядок.
-- Представлення виконується з правами власника, тож колонкові права й RLS на student тут не заважають.
CREATE VIEW v_my_student WITH (security_barrier) AS
SELECT s.id, s.group_id, s.subgroup_no, s.full_name, s.short_name, s.record_book_no, s.birth_date,
       s.email, s.phone
FROM student s
WHERE s.id = fn_app_student_id();
COMMENT ON VIEW v_my_student IS 'Профіль поточного студента (fn_app_student_id)';
