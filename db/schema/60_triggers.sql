-- =====================================================================
-- 60. Тригери бізнес-правил
--
-- Принципи:
--  * Правило, яке можна виразити декларативно (CHECK, FK, UNIQUE, EXCLUDE),
--    виражається декларативно. Тригери — лише для правил над кількома
--    таблицями або агрегатами.
--  * Між-табличний інваріант захищається з ОБОХ боків (напр. місткість
--    аудиторії перевіряється і при постановці заняття, і при зміні аудиторії).
--  * Агрегатні правила (суми годин) під READ COMMITTED вразливі до гонок,
--    тому тригери блокують "батьківський" рядок (FOR NO KEY UPDATE) у
--    фіксованому порядку: рядок плану -> викладач; навантаження -> група.
--  * Помилки мають власні SQLSTATE класу TT та ім'я правила в полі CONSTRAINT,
--    щоб застосунок міг перекласти їх на зрозумілі повідомлення.
-- =====================================================================

-- ---------------------------------------------------------------------
-- Календар
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_semester_check() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_year academic_year;
BEGIN
    SELECT * INTO v_year FROM academic_year WHERE id = NEW.academic_year_id;
    IF FOUND AND (NEW.starts_on < v_year.starts_on OR NEW.ends_on > v_year.ends_on) THEN
        RAISE EXCEPTION 'Семестр % (% — %) виходить за межі навчального року % (% — %)',
                NEW.term, NEW.starts_on, NEW.ends_on, v_year.name, v_year.starts_on, v_year.ends_on
            USING ERRCODE = 'TT001', CONSTRAINT = 'rule_semester_in_year', TABLE = 'semester';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_semester_check
    BEFORE INSERT OR UPDATE ON semester
    FOR EACH ROW EXECUTE FUNCTION fn_trg_semester_check();

CREATE FUNCTION fn_trg_study_week_check() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_sem semester;
BEGIN
    SELECT * INTO v_sem FROM semester WHERE id = NEW.semester_id;
    IF FOUND AND v_sem.starts_on + 7 * (NEW.week_no - 1) > v_sem.ends_on THEN
        RAISE EXCEPTION 'Тиждень % виходить за межі семестру (% — %)', NEW.week_no, v_sem.starts_on, v_sem.ends_on
            USING ERRCODE = 'TT001', CONSTRAINT = 'rule_week_in_semester', TABLE = 'study_week';
    END IF;
    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_study_week_check
    BEFORE INSERT OR UPDATE ON study_week
    FOR EACH ROW EXECUTE FUNCTION fn_trg_study_week_check();

-- ---------------------------------------------------------------------
-- Група та підгрупи: 0 або 2 підгрупи, сума студентів = студентам групи,
-- аудиторії поточного розкладу вміщують групу/підгрупу.
-- ВІДКЛАДЕНИЙ тригер-обмеження: перевірка виконується під час COMMIT, тому
-- групу, обидві підгрупи і зміну чисельності можна вносити кількома командами.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_check_group_consistency(p_group_id integer) RETURNS void LANGUAGE plpgsql AS $$
DECLARE
    v_group  study_group;
    v_cnt    integer;
    v_sum    integer;
    v_bad    record;
BEGIN
    SELECT * INTO v_group FROM study_group WHERE id = p_group_id;
    IF NOT FOUND THEN
        RETURN;                                   -- групу видалено разом із підгрупами
    END IF;

    SELECT count(*), coalesce(sum(students_count), 0) INTO v_cnt, v_sum
    FROM subgroup WHERE group_id = p_group_id;

    IF v_cnt NOT IN (0, 2) THEN
        RAISE EXCEPTION 'Група % має % підгруп(у): допускається 0 або 2', p_group_id, v_cnt
            USING ERRCODE = 'TT050', CONSTRAINT = 'rule_subgroups_complete', TABLE = 'subgroup';
    END IF;
    IF v_cnt = 2 AND v_sum <> v_group.students_count THEN
        RAISE EXCEPTION 'Сума студентів підгруп (%) не дорівнює кількості студентів групи (%)',
                v_sum, v_group.students_count
            USING ERRCODE = 'TT050', CONSTRAINT = 'rule_subgroups_sum', TABLE = 'subgroup';
    END IF;

    -- Місткість аудиторій у розкладі поточних і майбутніх семестрів
    SELECT s.id AS slot_id, r.capacity, coalesce(sg.students_count, v_group.students_count) AS need
    INTO v_bad
    FROM schedule_slot s
    JOIN semester sem ON sem.id = s.semester_id AND sem.ends_on >= current_date
    JOIN workload_assignment w ON w.id = s.workload_id
    JOIN classroom r ON r.id = s.classroom_id
    LEFT JOIN subgroup sg ON sg.group_id = w.group_id AND sg.subgroup_no = w.subgroup_no
    WHERE s.group_id = p_group_id
      AND r.capacity < coalesce(sg.students_count, v_group.students_count)
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Слот розкладу %: аудиторія на % місць замала для % студентів',
                v_bad.slot_id, v_bad.capacity, v_bad.need
            USING ERRCODE = 'TT052', CONSTRAINT = 'rule_group_fits_rooms', TABLE = 'study_group';
    END IF;
END;
$$;

CREATE FUNCTION fn_trg_group_consistency() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
    IF TG_TABLE_NAME = 'subgroup' THEN
        IF TG_OP IN ('UPDATE', 'DELETE') THEN
            PERFORM fn_check_group_consistency(OLD.group_id);
        END IF;
        IF TG_OP IN ('INSERT', 'UPDATE') THEN
            PERFORM fn_check_group_consistency(NEW.group_id);
        END IF;
    ELSE
        PERFORM fn_check_group_consistency(NEW.id);
    END IF;
    RETURN NULL;
END;
$$;

CREATE CONSTRAINT TRIGGER trg_subgroup_consistency
    AFTER INSERT OR UPDATE OR DELETE ON subgroup
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION fn_trg_group_consistency();

CREATE CONSTRAINT TRIGGER trg_group_size_consistency
    AFTER UPDATE OF students_count ON study_group
    DEFERRABLE INITIALLY DEFERRED
    FOR EACH ROW EXECUTE FUNCTION fn_trg_group_consistency();

-- ---------------------------------------------------------------------
-- Викладач: період роботи має перетинатися з семестрами його навантаження
-- (зворотний бік правила з fn_trg_workload_check).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_teacher_employment() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_bad record;
BEGIN
    SELECT s.id, s.starts_on, s.ends_on INTO v_bad
    FROM workload_assignment w
    JOIN semester s ON s.id = w.semester_id
    WHERE w.teacher_id = NEW.id
      AND (s.ends_on < NEW.hired_on OR s.starts_on > NEW.dismissed_on)
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Викладач має навантаження в семестрі % — %, що не перетинається з періодом роботи',
                v_bad.starts_on, v_bad.ends_on
            USING ERRCODE = 'TT022', CONSTRAINT = 'rule_teacher_employment', TABLE = 'teacher';
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER trg_teacher_employment
    AFTER UPDATE OF hired_on, dismissed_on ON teacher
    FOR EACH ROW
    WHEN (OLD.hired_on IS DISTINCT FROM NEW.hired_on OR OLD.dismissed_on IS DISTINCT FROM NEW.dismissed_on)
    EXECUTE FUNCTION fn_trg_teacher_employment();

-- ---------------------------------------------------------------------
-- Аудиторія: зменшення місткості або зміна типу не може зламати
-- розклад поточних і майбутніх семестрів (зворотний бік правил слоту).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_classroom_check() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_bad record;
BEGIN
    SELECT s.id AS slot_id, coalesce(sg.students_count, g.students_count) AS need,
           fn_room_fits(ci.lesson_type_id, ci.discipline_id, NEW.room_type_id) AS fits
    INTO v_bad
    FROM schedule_slot s
    JOIN semester sem ON sem.id = s.semester_id AND sem.ends_on >= current_date
    JOIN workload_assignment w ON w.id = s.workload_id
    JOIN curriculum_item ci ON ci.id = w.curriculum_item_id
    JOIN study_group g ON g.id = w.group_id
    LEFT JOIN subgroup sg ON sg.group_id = w.group_id AND sg.subgroup_no = w.subgroup_no
    WHERE s.classroom_id = NEW.id
      AND (NEW.capacity < coalesce(sg.students_count, g.students_count)
           OR NOT fn_room_fits(ci.lesson_type_id, ci.discipline_id, NEW.room_type_id))
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Зміна аудиторії ламає слот розкладу % (потрібно місць: %; %)',
                v_bad.slot_id, v_bad.need,
                CASE WHEN v_bad.fits THEN 'тип приміщення підходить' ELSE 'тип приміщення не підходить' END
            USING ERRCODE = 'TT051', CONSTRAINT = 'rule_classroom_in_use', TABLE = 'classroom';
    END IF;
    RETURN NULL;
END;
$$;
CREATE TRIGGER trg_classroom_check
    AFTER UPDATE OF capacity, room_type_id ON classroom
    FOR EACH ROW
    WHEN (NEW.capacity < OLD.capacity OR NEW.room_type_id <> OLD.room_type_id)
    EXECUTE FUNCTION fn_trg_classroom_check();

-- ---------------------------------------------------------------------
-- Рядок навчального плану
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_curriculum_item_check() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
    v_lt      lesson_type;
    v_pol     policy;
    v_course  integer;
    v_years   integer;
    v_bad     record;
BEGIN
    SELECT * INTO v_lt FROM lesson_type WHERE id = NEW.lesson_type_id;
    IF NOT FOUND THEN
        RETURN NEW;                               -- про порушення FK повідомить PostgreSQL
    END IF;
    SELECT * INTO v_pol FROM policy;

    -- Поділ на підгрупи за замовчуванням — з виду заняття (якщо група поділена)
    IF NEW.by_subgroups IS NULL THEN
        NEW.by_subgroups := v_lt.split_by_default
                            AND EXISTS (SELECT 1 FROM subgroup WHERE group_id = NEW.group_id);
    END IF;

    IF NEW.by_subgroups AND NOT v_lt.splittable THEN
        RAISE EXCEPTION 'Вид заняття «%» не може проводитися по підгрупах', v_lt.name
            USING ERRCODE = 'TT010', CONSTRAINT = 'rule_split_allowed', TABLE = 'curriculum_item';
    END IF;
    IF NEW.by_subgroups AND NOT EXISTS (SELECT 1 FROM subgroup WHERE group_id = NEW.group_id) THEN
        RAISE EXCEPTION 'Групу не поділено на підгрупи'
            USING ERRCODE = 'TT010', CONSTRAINT = 'rule_split_requires_subgroups', TABLE = 'curriculum_item';
    END IF;

    IF v_lt.is_scheduled AND NEW.hours % v_pol.hours_per_pair <> 0 THEN
        RAISE EXCEPTION 'Обсяг аудиторного заняття (% год) має бути кратним тривалості пари (% год)',
                NEW.hours, v_pol.hours_per_pair
            USING ERRCODE = 'TT011', CONSTRAINT = 'rule_hours_per_pair', TABLE = 'curriculum_item';
    END IF;

    SELECT y.start_year - g.admission_year + 1, g.study_years INTO v_course, v_years
    FROM semester s
    JOIN academic_year y ON y.id = s.academic_year_id
    CROSS JOIN study_group g
    WHERE s.id = NEW.semester_id AND g.id = NEW.group_id;
    IF FOUND AND v_course NOT BETWEEN 1 AND v_years THEN
        RAISE EXCEPTION 'Група не навчається в цьому навчальному році (обчислений курс: %)', v_course
            USING ERRCODE = 'TT012', CONSTRAINT = 'rule_group_studies_in_year', TABLE = 'curriculum_item';
    END IF;

    IF TG_OP = 'UPDATE' THEN
        IF (NEW.by_subgroups IS DISTINCT FROM OLD.by_subgroups OR NEW.lesson_type_id <> OLD.lesson_type_id)
           AND EXISTS (SELECT 1 FROM workload_assignment WHERE curriculum_item_id = NEW.id) THEN
            RAISE EXCEPTION 'Не можна змінити вид заняття чи поділ на підгрупи, поки розподілено навантаження'
                USING ERRCODE = 'TT013', CONSTRAINT = 'rule_curriculum_locked', TABLE = 'curriculum_item';
        END IF;

        SELECT subgroup_no, sum(hours) AS assigned INTO v_bad
        FROM workload_assignment
        WHERE curriculum_item_id = NEW.id
        GROUP BY subgroup_no
        HAVING sum(hours) > NEW.hours
        LIMIT 1;
        IF FOUND THEN
            RAISE EXCEPTION 'Уже розподілено % год, що більше нового обсягу плану (% год)', v_bad.assigned, NEW.hours
                USING ERRCODE = 'TT021', CONSTRAINT = 'rule_plan_hours', TABLE = 'curriculum_item';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_curriculum_item_check
    BEFORE INSERT OR UPDATE ON curriculum_item
    FOR EACH ROW EXECUTE FUNCTION fn_trg_curriculum_item_check();

-- ---------------------------------------------------------------------
-- Педагогічне навантаження.
-- SECURITY DEFINER: блокування FOR NO KEY UPDATE вимагає права UPDATE на
-- таблицю, якого диспетчер не має (довідник викладачів — лише для адміна).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_workload_check() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
DECLARE
    v_ci        curriculum_item;
    v_t         teacher;
    v_sem       semester;
    v_pol       policy;
    v_assigned  integer;
    v_total     integer;
    v_norm      integer;
BEGIN
    -- (1) Блокування №1: рядок плану (серіалізує паралельний розподіл одного рядка)
    SELECT * INTO v_ci FROM curriculum_item WHERE id = NEW.curriculum_item_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RETURN NEW;                               -- про порушення FK повідомить PostgreSQL
    END IF;

    -- (2) Денормалізовані колонки заповнюються з рядка плану; узгодженість гарантує складений FK
    NEW.semester_id := v_ci.semester_id;
    NEW.group_id    := v_ci.group_id;

    -- (3) Відповідність поділу на підгрупи
    IF v_ci.by_subgroups AND NEW.subgroup_no IS NULL THEN
        RAISE EXCEPTION 'Заняття за планом проводиться по підгрупах: вкажіть номер підгрупи'
            USING ERRCODE = 'TT020', CONSTRAINT = 'rule_workload_subgroup', TABLE = 'workload_assignment';
    ELSIF NOT v_ci.by_subgroups AND NEW.subgroup_no IS NOT NULL THEN
        RAISE EXCEPTION 'Заняття за планом проводиться для всієї групи: підгрупу вказувати не можна'
            USING ERRCODE = 'TT020', CONSTRAINT = 'rule_workload_subgroup', TABLE = 'workload_assignment';
    END IF;

    -- (4) Розподілені години не перевищують план (для кожної підгрупи окремо)
    SELECT coalesce(sum(hours), 0) INTO v_assigned
    FROM workload_assignment
    WHERE curriculum_item_id = NEW.curriculum_item_id
      AND subgroup_no IS NOT DISTINCT FROM NEW.subgroup_no
      AND id <> NEW.id;
    IF v_assigned + NEW.hours > v_ci.hours THEN
        RAISE EXCEPTION 'Розподілено % год при % год за планом (перевищення на % год)',
                v_assigned + NEW.hours, v_ci.hours, v_assigned + NEW.hours - v_ci.hours
            USING ERRCODE = 'TT021', CONSTRAINT = 'rule_plan_hours', TABLE = 'workload_assignment';
    END IF;

    -- (5) Блокування №2: викладач (серіалізує паралельні призначення одному викладачу)
    SELECT * INTO v_t FROM teacher WHERE id = NEW.teacher_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RETURN NEW;
    END IF;

    SELECT * INTO v_sem FROM semester WHERE id = NEW.semester_id;
    IF v_t.hired_on > v_sem.ends_on OR v_t.dismissed_on < v_sem.starts_on THEN
        RAISE EXCEPTION 'Викладач % не працює в коледжі в семестрі % — %', v_t.short_name, v_sem.starts_on, v_sem.ends_on
            USING ERRCODE = 'TT022', CONSTRAINT = 'rule_teacher_employment', TABLE = 'workload_assignment';
    END IF;

    -- (6) Річне навантаження: жорстка межа і попередження про перевищення норми ставки
    SELECT * INTO v_pol FROM policy;
    SELECT coalesce(sum(w.hours), 0) + NEW.hours INTO v_total
    FROM workload_assignment w
    JOIN semester s ON s.id = w.semester_id
    WHERE w.teacher_id = NEW.teacher_id
      AND s.academic_year_id = v_sem.academic_year_id
      AND w.id <> NEW.id;

    IF v_total > v_pol.hard_limit_hours THEN
        RAISE EXCEPTION 'Річне навантаження викладача % становитиме % год і перевищить граничні % год (% ставки)',
                v_t.short_name, v_total, v_pol.hard_limit_hours, v_pol.max_rate
            USING ERRCODE = 'TT023', CONSTRAINT = 'rule_teacher_hard_limit', TABLE = 'workload_assignment';
    END IF;

    v_norm := round(v_t.rate * v_pol.hours_per_rate);
    IF v_total > v_norm THEN
        RAISE WARNING 'Навантаження викладача % (% год) перевищує норму ставки % (% год)',
                v_t.short_name, v_total, v_t.rate, v_norm
            USING HINT = 'Допускається до граничних ' || v_pol.hard_limit_hours || ' год';
    END IF;

    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_workload_check
    BEFORE INSERT OR UPDATE ON workload_assignment
    FOR EACH ROW EXECUTE FUNCTION fn_trg_workload_check();

-- ---------------------------------------------------------------------
-- Слот розкладу: заповнення денормалізованих колонок і правила, які не
-- виражаються через EXCLUDE (тип і місткість аудиторії, ліміт пар на день,
-- години в розкладі ≤ годин навантаження).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_slot_check() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
DECLARE
    v_w      workload_assignment;
    v_ci     curriculum_item;
    v_lt     lesson_type;
    v_room   classroom;
    v_need   integer;
    v_pol    policy;
    v_pairs  integer;
    v_hours  integer;
BEGIN
    -- (1) Блокування навантаження: серіалізує паралельне редагування його слотів
    SELECT * INTO v_w FROM workload_assignment WHERE id = NEW.workload_id FOR NO KEY UPDATE;
    IF NOT FOUND THEN
        RETURN NEW;                               -- про порушення FK повідомить PostgreSQL
    END IF;

    -- (2) Денормалізовані колонки для EXCLUDE копіюються з навантаження
    NEW.teacher_id  := v_w.teacher_id;
    NEW.group_id    := v_w.group_id;
    NEW.semester_id := v_w.semester_id;
    NEW.subgroups   := v_w.subgroups;

    SELECT * INTO v_ci FROM curriculum_item WHERE id = v_w.curriculum_item_id;
    SELECT * INTO v_lt FROM lesson_type WHERE id = v_ci.lesson_type_id;

    -- (3) Позааудиторні види роботи не ставляться в сітку пар
    IF NOT v_lt.is_scheduled THEN
        RAISE EXCEPTION 'Вид роботи «%» не потребує розміщення в розкладі', v_lt.name
            USING ERRCODE = 'TT030', CONSTRAINT = 'rule_type_is_scheduled', TABLE = 'schedule_slot';
    END IF;

    -- (4) Тип і місткість аудиторії
    SELECT * INTO v_room FROM classroom WHERE id = NEW.classroom_id;
    IF FOUND THEN
        IF NOT fn_room_fits(v_ci.lesson_type_id, v_ci.discipline_id, v_room.room_type_id) THEN
            RAISE EXCEPTION 'Аудиторія %-% не підходить за типом для заняття «%»',
                    v_room.building, v_room.room_no, v_lt.name
                USING ERRCODE = 'TT031', CONSTRAINT = 'rule_room_type', TABLE = 'schedule_slot';
        END IF;

        IF v_w.subgroup_no IS NULL THEN
            SELECT students_count INTO v_need FROM study_group WHERE id = v_w.group_id;
        ELSE
            SELECT students_count INTO v_need FROM subgroup
            WHERE group_id = v_w.group_id AND subgroup_no = v_w.subgroup_no;
        END IF;
        IF v_room.capacity < v_need THEN
            RAISE EXCEPTION 'Аудиторія %-% на % місць замала для % студентів',
                    v_room.building, v_room.room_no, v_room.capacity, v_need
                USING ERRCODE = 'TT032', CONSTRAINT = 'rule_room_capacity', TABLE = 'schedule_slot';
        END IF;
    END IF;

    -- (5) Не більше max_pairs_per_day пар на день для кожного студента:
    --     рахуємо окремо для кожної комбінації "парність тижня × підгрупа",
    --     яку покриває новий слот. Блокування групи серіалізує паралельні зміни її дня.
    PERFORM 1 FROM study_group WHERE id = NEW.group_id FOR NO KEY UPDATE;
    SELECT * INTO v_pol FROM policy;
    SELECT coalesce(max(x.cnt), 0) INTO v_pairs
    FROM (SELECT count(*) AS cnt
          FROM generate_series(lower(NEW.weeks), upper(NEW.weeks) - 1) AS wk,
               generate_series(lower(NEW.subgroups), upper(NEW.subgroups) - 1) AS sg,
               schedule_slot s
          WHERE s.semester_id = NEW.semester_id
            AND s.group_id = NEW.group_id
            AND s.day_of_week = NEW.day_of_week
            AND s.id <> NEW.id
            AND s.weeks @> wk
            AND s.subgroups @> sg
          GROUP BY wk, sg) AS x;
    IF v_pairs + 1 > v_pol.max_pairs_per_day THEN
        RAISE EXCEPTION 'У групи вже % пар у цей день: максимум %', v_pairs, v_pol.max_pairs_per_day
            USING ERRCODE = 'TT033', CONSTRAINT = 'rule_max_pairs_per_day', TABLE = 'schedule_slot';
    END IF;

    -- (6) Години в розкладі не перевищують години навантаження
    SELECT coalesce(sum(fn_slot_hours(s.semester_id, s.weeks)), 0)
           + fn_slot_hours(NEW.semester_id, NEW.weeks)
    INTO v_hours
    FROM schedule_slot s
    WHERE s.workload_id = NEW.workload_id
      AND s.id <> NEW.id;
    IF v_hours > v_w.hours THEN
        RAISE EXCEPTION 'У розкладі буде % год, а за навантаженням лише % год', v_hours, v_w.hours
            USING ERRCODE = 'TT034', CONSTRAINT = 'rule_schedule_hours', TABLE = 'schedule_slot';
    END IF;

    RETURN NEW;
END;
$$;
CREATE TRIGGER trg_slot_check
    BEFORE INSERT OR UPDATE ON schedule_slot
    FOR EACH ROW EXECUTE FUNCTION fn_trg_slot_check();

-- ---------------------------------------------------------------------
-- Журнал занять: STATEMENT-level тригери з transition tables.
-- Масова вставка (генерація семестру — десятки тисяч рядків) перевіряється
-- ОДНИМ множинним запитом замість тисяч викликів рядкового тригера.
-- SECURITY DEFINER: перевірка має бачити ВСІ заняття й дати роботи викладачів, навіть
-- коли зміну робить викладач (tt_teacher не читає teacher.hired_on, а RLS на
-- lesson_occurrence не повинна приховувати від перевірки чужі заміни).
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_occurrence_validate() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
DECLARE
    v_bad record;
BEGIN
    -- (1) Дата відповідає слоту: день тижня, навчальний тиждень семестру, парність
    SELECT n.id, n.slot_id, n.lesson_date INTO v_bad
    FROM new_rows n
    JOIN schedule_slot s ON s.id = n.slot_id
    JOIN semester sem    ON sem.id = s.semester_id
    LEFT JOIN study_week w ON w.semester_id = s.semester_id
                          AND n.lesson_date >= sem.starts_on
                          AND w.week_no = (n.lesson_date - sem.starts_on) / 7 + 1
    WHERE extract(isodow FROM n.lesson_date) <> s.day_of_week
       OR w.week_no IS NULL
       OR NOT w.is_teaching
       OR NOT s.weeks @> w.parity::integer
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Дата % не відповідає слоту розкладу % (день тижня, навчальний тиждень або чисельник/знаменник)',
                v_bad.lesson_date, v_bad.slot_id
            USING ERRCODE = 'TT040', CONSTRAINT = 'rule_occurrence_date', TABLE = 'lesson_occurrence';
    END IF;

    -- (2) Проведеним може бути лише заняття, дата якого вже настала
    SELECT n.id, n.lesson_date, n.status INTO v_bad
    FROM new_rows n
    WHERE n.status IN ('conducted', 'replaced')
      AND n.lesson_date > current_date
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Заняття % ще не відбулося — статус «%» неможливий', v_bad.lesson_date, fn_status_name(v_bad.status)
            USING ERRCODE = 'TT042', CONSTRAINT = 'rule_occurrence_not_future', TABLE = 'lesson_occurrence';
    END IF;

    -- (3) Фактичний викладач працював у коледжі на дату заняття
    SELECT n.id, n.lesson_date, t.short_name INTO v_bad
    FROM new_rows n
    JOIN schedule_slot s ON s.id = n.slot_id
    JOIN teacher t ON t.id = coalesce(n.substitute_teacher_id, s.teacher_id)
    WHERE n.status IN ('conducted', 'replaced')
      AND (n.lesson_date < t.hired_on OR n.lesson_date > t.dismissed_on)
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Викладач % не працював у коледжі % ', v_bad.short_name, v_bad.lesson_date
            USING ERRCODE = 'TT041', CONSTRAINT = 'rule_teacher_employed_on_date', TABLE = 'lesson_occurrence';
    END IF;

    -- (4) Заміна: замінювач — не викладач за розкладом і в цей час не зайнятий
    --     власною парою (не скасованою і не переданою іншому) чи іншою заміною.
    SELECT n.id, n.lesson_date, n.substitute_teacher_id INTO v_bad
    FROM new_rows n
    JOIN schedule_slot s ON s.id = n.slot_id
    WHERE n.substitute_teacher_id IS NOT NULL
      AND (n.substitute_teacher_id = s.teacher_id
           OR EXISTS (SELECT 1
                      FROM schedule_slot s2
                      JOIN lesson_occurrence o2 ON o2.slot_id = s2.id AND o2.lesson_date = n.lesson_date
                      WHERE s2.semester_id = s.semester_id
                        AND s2.teacher_id = n.substitute_teacher_id
                        AND s2.day_of_week = s.day_of_week
                        AND s2.pair_no = s.pair_no
                        AND o2.status IN ('planned', 'conducted'))
           OR EXISTS (SELECT 1
                      FROM lesson_occurrence o3
                      JOIN schedule_slot s3 ON s3.id = o3.slot_id
                      WHERE o3.substitute_teacher_id = n.substitute_teacher_id
                        AND o3.lesson_date = n.lesson_date
                        AND s3.pair_no = s.pair_no
                        AND o3.id <> n.id))
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Заміна % (викладач %): замінювач збігається з викладачем за розкладом або зайнятий у цей час',
                v_bad.lesson_date, v_bad.substitute_teacher_id
            USING ERRCODE = 'TT041', CONSTRAINT = 'rule_substitute_available', TABLE = 'lesson_occurrence';
    END IF;

    -- (5) Симетрично: викладач, що проводить власну пару, не може в цей час когось заміняти
    SELECT n.id, n.lesson_date, s.teacher_id INTO v_bad
    FROM new_rows n
    JOIN schedule_slot s ON s.id = n.slot_id
    WHERE n.status IN ('planned', 'conducted')
      AND EXISTS (SELECT 1
                  FROM lesson_occurrence o3
                  JOIN schedule_slot s3 ON s3.id = o3.slot_id
                  WHERE o3.substitute_teacher_id = s.teacher_id
                    AND o3.lesson_date = n.lesson_date
                    AND s3.pair_no = s.pair_no)
    LIMIT 1;
    IF FOUND THEN
        RAISE EXCEPTION 'Викладач % у цей час (% , пара) вже проводить заміну', v_bad.teacher_id, v_bad.lesson_date
            USING ERRCODE = 'TT041', CONSTRAINT = 'rule_substitute_available', TABLE = 'lesson_occurrence';
    END IF;

    RETURN NULL;
END;
$$;
CREATE TRIGGER trg_occurrence_validate_ins
    AFTER INSERT ON lesson_occurrence
    REFERENCING NEW TABLE AS new_rows
    FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_occurrence_validate();
CREATE TRIGGER trg_occurrence_validate_upd
    AFTER UPDATE ON lesson_occurrence
    REFERENCING NEW TABLE AS new_rows
    FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_occurrence_validate();

-- ---------------------------------------------------------------------
-- Аудит змін навантаження та розкладу (statement-level, transition tables).
-- SECURITY DEFINER: користувачі не мають права писати в change_log напряму.
-- ---------------------------------------------------------------------
CREATE FUNCTION fn_trg_audit() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = timetable, ext, pg_temp AS $$
BEGIN
    IF TG_OP = 'INSERT' THEN
        INSERT INTO change_log (table_name, operation, row_id, new_data)
        SELECT TG_TABLE_NAME, TG_OP, n.id, to_jsonb(n) FROM new_rows n;
    ELSIF TG_OP = 'UPDATE' THEN
        INSERT INTO change_log (table_name, operation, row_id, old_data, new_data)
        SELECT TG_TABLE_NAME, TG_OP, n.id, to_jsonb(o), to_jsonb(n)
        FROM new_rows n
        JOIN old_rows o ON o.id = n.id;
    ELSE
        INSERT INTO change_log (table_name, operation, row_id, old_data)
        SELECT TG_TABLE_NAME, TG_OP, o.id, to_jsonb(o) FROM old_rows o;
    END IF;
    RETURN NULL;
END;
$$;

CREATE TRIGGER trg_workload_audit_ins AFTER INSERT ON workload_assignment
    REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_audit();
CREATE TRIGGER trg_workload_audit_upd AFTER UPDATE ON workload_assignment
    REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_audit();
CREATE TRIGGER trg_workload_audit_del AFTER DELETE ON workload_assignment
    REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_audit();

CREATE TRIGGER trg_slot_audit_ins AFTER INSERT ON schedule_slot
    REFERENCING NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_audit();
CREATE TRIGGER trg_slot_audit_upd AFTER UPDATE ON schedule_slot
    REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_audit();
CREATE TRIGGER trg_slot_audit_del AFTER DELETE ON schedule_slot
    REFERENCING OLD TABLE AS old_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_audit();

-- Журнал занять: аудит лише змін (статус, заміна) — хто й коли позначив заняття.
-- Вставки не аудіюються: генерація семестру створює десятки тисяч запланованих занять.
CREATE TRIGGER trg_occurrence_audit_upd AFTER UPDATE ON lesson_occurrence
    REFERENCING OLD TABLE AS old_rows NEW TABLE AS new_rows FOR EACH STATEMENT EXECUTE FUNCTION fn_trg_audit();
