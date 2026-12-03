-- =====================================================================
-- 40. Розклад занять, журнал фактично проведених занять, журнал змін
-- =====================================================================

-- ---------------------------------------------------------------------
-- Слот розкладу (шаблон на семестр): навантаження стоїть у певний день,
-- пару, на певних тижнях (щотижня / чисельник / знаменник) в аудиторії.
--
-- teacher_id, group_id, semester_id, subgroups — КОНТРОЛЬОВАНА ДЕНОРМАЛІЗАЦІЯ:
-- вони потрібні обмеженням EXCLUDE (декларативний захист від конфліктів),
-- а складений FK на workload_assignment гарантує, що значення не розійдуться
-- (ON UPDATE CASCADE: зміна викладача в навантаженні переноситься в розклад
-- і заново перевіряється EXCLUDE).
--
-- Кодування тижнів діапазоном int4range:
--   [1,3) — щотижня, [1,2) — чисельник, [2,3) — знаменник.
-- Оператор && (перетин) робить конфліктом "щотижня" з будь-яким тижнем,
-- але дозволяє чисельник і знаменник в одній клітинці.
-- ---------------------------------------------------------------------
CREATE TABLE schedule_slot (
    id            integer   GENERATED ALWAYS AS IDENTITY,
    workload_id   integer   NOT NULL,
    teacher_id    integer   NOT NULL,
    group_id      integer   NOT NULL,
    semester_id   smallint  NOT NULL,
    subgroups     int4range NOT NULL,
    day_of_week   smallint  NOT NULL,
    pair_no       smallint  NOT NULL,
    weeks         int4range NOT NULL,
    classroom_id  smallint  NOT NULL,
    week_kind     text GENERATED ALWAYS AS (
                      CASE WHEN weeks = int4range(1, 2) THEN 'чисельник'
                           WHEN weeks = int4range(2, 3) THEN 'знаменник'
                           ELSE 'щотижня' END) VIRTUAL,
    CONSTRAINT pk_schedule_slot PRIMARY KEY (id),
    CONSTRAINT fk_slot_workload FOREIGN KEY (workload_id, teacher_id, group_id, semester_id, subgroups)
        REFERENCES workload_assignment (id, teacher_id, group_id, semester_id, subgroups)
        ON UPDATE CASCADE ON DELETE CASCADE,
    CONSTRAINT fk_slot_pair      FOREIGN KEY (pair_no)      REFERENCES pair_slot,
    CONSTRAINT fk_slot_classroom FOREIGN KEY (classroom_id) REFERENCES classroom,
    CONSTRAINT ck_slot_day       CHECK (day_of_week BETWEEN 1 AND 6),
    CONSTRAINT ck_slot_weeks     CHECK (weeks     IN (int4range(1, 3), int4range(1, 2), int4range(2, 3))),
    CONSTRAINT ck_slot_subgroups CHECK (subgroups IN (int4range(1, 3), int4range(1, 2), int4range(2, 3))),
    -- Викладач не може вести дві пари одночасно
    CONSTRAINT ex_slot_teacher EXCLUDE USING gist (
        semester_id WITH =, teacher_id WITH =, day_of_week WITH =, pair_no WITH =, weeks WITH &&),
    -- Група / підгрупа не може мати дві пари одночасно (пара для всієї групи конфліктує з парою підгрупи)
    CONSTRAINT ex_slot_group EXCLUDE USING gist (
        semester_id WITH =, group_id WITH =, day_of_week WITH =, pair_no WITH =,
        weeks WITH &&, subgroups WITH &&),
    -- Аудиторія не може бути зайнята двічі одночасно
    CONSTRAINT ex_slot_classroom EXCLUDE USING gist (
        semester_id WITH =, classroom_id WITH =, day_of_week WITH =, pair_no WITH =, weeks WITH &&)
);
CREATE INDEX ix_slot_workload ON schedule_slot (workload_id);
-- Розширена статистика (perf: Q11): семестр і група залежні (див. 30_planning.sql)
CREATE STATISTICS st_slot_semester_group (mcv) ON semester_id, group_id FROM schedule_slot;
ALTER STATISTICS st_slot_semester_group SET STATISTICS 10000;
COMMENT ON STATISTICS st_slot_semester_group IS 'Спільний розподіл (семестр, група) слотів розкладу';
COMMENT ON TABLE  schedule_slot IS 'Слот розкладу на семестр; конфлікти викладача/групи/аудиторії виключені обмеженнями EXCLUDE';
COMMENT ON COLUMN schedule_slot.weeks       IS '[1,3) щотижня, [1,2) чисельник, [2,3) знаменник';
COMMENT ON COLUMN schedule_slot.subgroups   IS '[1,3) вся група, [1,2) підгрупа 1, [2,3) підгрупа 2 (з навантаження)';
COMMENT ON COLUMN schedule_slot.day_of_week IS '1 — понеділок … 6 — субота (ISO)';

-- ---------------------------------------------------------------------
-- Журнал занять: конкретне заняття слоту на конкретну дату.
-- Найбільша таблиця БД (у режимі large — 1–2 млн рядків): основний
-- об'єкт лабораторії оптимізації запитів.
-- Фактичний викладач = coalesce(substitute_teacher_id, slot.teacher_id) —
-- зберігається лише замінювач, тому немає дублювання викладача слоту (3НФ).
-- fillfactor = 90: запас місця на сторінці для HOT-оновлень статусу
-- (кожне заняття хоча б раз змінює статус planned -> conducted).
-- ---------------------------------------------------------------------
CREATE TYPE lesson_status AS ENUM ('planned', 'conducted', 'cancelled', 'replaced');
COMMENT ON TYPE lesson_status IS 'Статус заняття: заплановано, проведено, скасовано, заміна';

CREATE TABLE lesson_occurrence (
    id                     bigint        GENERATED ALWAYS AS IDENTITY,
    slot_id                integer       NOT NULL,
    lesson_date            date          NOT NULL,
    status                 lesson_status NOT NULL DEFAULT 'planned',
    substitute_teacher_id  integer,
    cancel_reason          text,
    note                   text,
    CONSTRAINT pk_lesson_occurrence PRIMARY KEY (id),
    CONSTRAINT fk_occurrence_slot       FOREIGN KEY (slot_id)               REFERENCES schedule_slot,
    CONSTRAINT fk_occurrence_substitute FOREIGN KEY (substitute_teacher_id) REFERENCES teacher,
    CONSTRAINT uq_occurrence UNIQUE (slot_id, lesson_date),
    CONSTRAINT ck_occurrence_substitute CHECK ((status = 'replaced') = (substitute_teacher_id IS NOT NULL)),
    CONSTRAINT ck_occurrence_weekday    CHECK (extract(isodow FROM lesson_date) BETWEEN 1 AND 6),
    CONSTRAINT ck_occurrence_note       CHECK (note IS NULL OR length(note) <= 500),
    -- причина буває лише в скасованого заняття: повернення статусу «проведено» вимагає її прибрати
    CONSTRAINT ck_occurrence_cancel_reason CHECK (
        cancel_reason IS NULL OR (status = 'cancelled' AND length(btrim(cancel_reason)) BETWEEN 1 AND 200))
) WITH (fillfactor = 90);
-- Часткий індекс: заміни становлять кілька відсотків рядків; потрібен FK і перевірці зайнятості замінювача
CREATE INDEX ix_occurrence_substitute ON lesson_occurrence (substitute_teacher_id, lesson_date)
    WHERE substitute_teacher_id IS NOT NULL;
COMMENT ON TABLE  lesson_occurrence IS 'Журнал занять (факт): дата, статус, заміна викладача';
COMMENT ON COLUMN lesson_occurrence.substitute_teacher_id IS 'Викладач, що провів заняття замість запланованого (лише для статусу replaced)';
COMMENT ON COLUMN lesson_occurrence.cancel_reason IS 'Причина скасування (лише для статусу cancelled; бачать студенти й викладач через v_lesson)';
-- Розширена статистика (perf: Q11): статус і дата залежні — «заплановано» буває лише в заняттях,
-- що ще не відбулися. Без неї «заплановані від дати» недооцінюються в 54 рази, «заплановані в минулому»
-- переоцінюються з 0 до 26 тис. Комбінацій (статус, дата) ~6 тис.: MCV на 100 значень (за замовчуванням)
-- їх не вміщує, на 10 000 — охоплює повністю.
CREATE STATISTICS st_occurrence_status_date (mcv) ON status, lesson_date FROM lesson_occurrence;
ALTER STATISTICS st_occurrence_status_date SET STATISTICS 10000;
COMMENT ON STATISTICS st_occurrence_status_date IS 'Спільний розподіл (статус, дата) занять журналу';

-- ---------------------------------------------------------------------
-- Журнал змін навантаження та розкладу (заповнюють statement-level тригери
-- з transition tables; прямий запис користувачам заборонено).
-- ---------------------------------------------------------------------
CREATE TABLE change_log (
    id          bigint      GENERATED ALWAYS AS IDENTITY,
    changed_at  timestamptz NOT NULL DEFAULT now(),
    db_user     text        NOT NULL DEFAULT session_user,
    app_user    text        DEFAULT nullif(current_setting('timetable.app_user', true), ''),
    table_name  text        NOT NULL,
    operation   text        NOT NULL,
    row_id      bigint      NOT NULL,
    old_data    jsonb,
    new_data    jsonb,
    CONSTRAINT pk_change_log PRIMARY KEY (id),
    CONSTRAINT ck_change_log_operation CHECK (operation IN ('INSERT', 'UPDATE', 'DELETE'))
);
CREATE INDEX ix_change_log_row ON change_log (table_name, row_id);
COMMENT ON TABLE  change_log IS 'Аудит змін навантаження та розкладу';
COMMENT ON COLUMN change_log.app_user IS 'Користувач вебзастосунку (SET timetable.app_user = ''…'' у транзакції)';
