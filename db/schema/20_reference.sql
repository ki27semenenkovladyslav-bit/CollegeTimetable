-- =====================================================================
-- 20. Домени, політика, довідники, календар
-- Конвенції імен: pk_ / fk_ / uq_ / ck_ / ex_ (EXCLUDE) / ix_ (індекси)
-- =====================================================================

-- ---------------------------------------------------------------------
-- Домени (типи з вбудованими обмеженнями)
-- ---------------------------------------------------------------------
CREATE DOMAIN nonempty_text AS text
    CONSTRAINT ck_nonempty_text CHECK (VALUE ~ '\S' AND VALUE = btrim(VALUE));
COMMENT ON DOMAIN nonempty_text IS 'Непорожній текст без пробілів на початку та в кінці';

-- Українські літери (без ё, ъ, ы, э), апостроф (' або ʼ), подвійне прізвище через дефіс.
CREATE DOMAIN person_name AS text
    CONSTRAINT ck_person_name
    CHECK (VALUE ~ '^[А-ЩЬЮЯҐЄІЇ][а-щьюяґєіїʼ'']+(-[А-ЩЬЮЯҐЄІЇ][а-щьюяґєіїʼ'']+)?$');
COMMENT ON DOMAIN person_name IS 'Прізвище / ім''я / по батькові українською, з великої літери';

-- Контакти осіб: адреса e-mail у нижньому регістрі та український мобільний номер у форматі E.164
CREATE DOMAIN email_address AS text
    CONSTRAINT ck_email_address CHECK (VALUE ~ '^[a-z0-9][a-z0-9._%+-]{0,63}@[a-z0-9-]+(\.[a-z0-9-]+)*\.[a-z]{2,24}$');
COMMENT ON DOMAIN email_address IS 'Адреса електронної пошти (нижній регістр)';

CREATE DOMAIN phone_ua AS text
    CONSTRAINT ck_phone_ua CHECK (VALUE ~ '^\+380[0-9]{9}$');
COMMENT ON DOMAIN phone_ua IS 'Номер телефону України у форматі +380XXXXXXXXX';

-- Діапазон часу (для розкладу дзвінків): власний range-тип
CREATE TYPE time_range AS RANGE (subtype = time);
COMMENT ON TYPE time_range IS 'Діапазон часу доби (початок і кінець пари)';

-- ---------------------------------------------------------------------
-- Політика навантаження та розкладу: рівно один рядок
-- ---------------------------------------------------------------------
CREATE TABLE policy (
    id                 boolean      NOT NULL DEFAULT true,
    hours_per_rate     smallint     NOT NULL DEFAULT 720,
    max_rate           numeric(3,2) NOT NULL DEFAULT 1.50,
    hours_per_pair     smallint     NOT NULL DEFAULT 2,
    max_pairs_per_day  smallint     NOT NULL DEFAULT 5,
    journal_edit_days  smallint              DEFAULT 14,
    hard_limit_hours   integer      GENERATED ALWAYS AS ((hours_per_rate * max_rate)::integer) STORED,
    CONSTRAINT pk_policy PRIMARY KEY (id),
    CONSTRAINT ck_policy_single_row     CHECK (id),
    CONSTRAINT ck_policy_hours_per_rate CHECK (hours_per_rate BETWEEN 1 AND 2000),
    CONSTRAINT ck_policy_max_rate       CHECK (max_rate BETWEEN 1 AND 2),
    CONSTRAINT ck_policy_hours_per_pair CHECK (hours_per_pair BETWEEN 1 AND 4),
    CONSTRAINT ck_policy_max_pairs      CHECK (max_pairs_per_day BETWEEN 1 AND 8),
    CONSTRAINT ck_policy_journal_days   CHECK (journal_edit_days BETWEEN 0 AND 365)
);
COMMENT ON TABLE  policy IS 'Політика: норма годин на ставку, граничне навантаження, тривалість пари, ліміт пар на день, вікно журналу';
COMMENT ON COLUMN policy.hours_per_rate    IS 'Норма навчальних годин на 1,0 ставки на рік';
COMMENT ON COLUMN policy.max_rate          IS 'Граничне навантаження у ставках (жорстка заборона понад нього)';
COMMENT ON COLUMN policy.hours_per_pair    IS 'Академічних годин в одній парі';
COMMENT ON COLUMN policy.max_pairs_per_day IS 'Максимум пар на день для студента групи';
COMMENT ON COLUMN policy.hard_limit_hours  IS 'Граничне річне навантаження, год (обчислюється)';
COMMENT ON COLUMN policy.journal_edit_days IS 'Скільки днів після заняття викладач може змінювати його статус у журналі (NULL — без обмеження; диспетчера не обмежує)';

INSERT INTO policy DEFAULT VALUES;

-- ---------------------------------------------------------------------
-- Типи приміщень і види занять
-- ---------------------------------------------------------------------
CREATE TABLE room_type (
    id    smallint      GENERATED ALWAYS AS IDENTITY,
    code  text          NOT NULL,
    name  nonempty_text NOT NULL,
    CONSTRAINT pk_room_type PRIMARY KEY (id),
    CONSTRAINT uq_room_type_code UNIQUE (code),
    CONSTRAINT uq_room_type_name UNIQUE (name),
    CONSTRAINT ck_room_type_code CHECK (code ~ '^[A-Z_]{2,20}$')
);
COMMENT ON TABLE room_type IS 'Тип приміщення: навчальний кабінет, лекційна аудиторія, комп''ютерний клас, лабораторія, спортзал';

CREATE TABLE lesson_type (
    id                 smallint      GENERATED ALWAYS AS IDENTITY,
    code               text          NOT NULL,
    name               nonempty_text NOT NULL,
    is_scheduled       boolean       NOT NULL,
    splittable         boolean       NOT NULL DEFAULT false,
    split_by_default   boolean       NOT NULL DEFAULT false,
    uses_profile_room  boolean       NOT NULL DEFAULT false,
    CONSTRAINT pk_lesson_type PRIMARY KEY (id),
    CONSTRAINT uq_lesson_type_code UNIQUE (code),
    CONSTRAINT uq_lesson_type_name UNIQUE (name),
    CONSTRAINT ck_lesson_type_code CHECK (code ~ '^[A-Z]{2,10}$'),
    CONSTRAINT ck_lesson_type_split_default CHECK (splittable OR NOT split_by_default),
    CONSTRAINT ck_lesson_type_unscheduled   CHECK (is_scheduled OR NOT (splittable OR uses_profile_room))
);
COMMENT ON TABLE  lesson_type IS 'Вид навчальної роботи (лекція, практичне, лабораторне, консультація, екзамен, курсова робота)';
COMMENT ON COLUMN lesson_type.is_scheduled      IS 'true — аудиторне заняття, ставиться в сітку пар; false — враховується лише в навантаженні';
COMMENT ON COLUMN lesson_type.splittable        IS 'Може проводитися окремо для підгруп';
COMMENT ON COLUMN lesson_type.split_by_default  IS 'Ділиться на підгрупи за замовчуванням (якщо в плані не вказано інше)';
COMMENT ON COLUMN lesson_type.uses_profile_room IS 'Проводиться в профільному приміщенні дисципліни (якщо воно задане)';

CREATE TABLE lesson_type_room_type (
    lesson_type_id  smallint NOT NULL,
    room_type_id    smallint NOT NULL,
    priority        smallint NOT NULL DEFAULT 1,
    CONSTRAINT pk_lesson_type_room_type PRIMARY KEY (lesson_type_id, room_type_id),
    CONSTRAINT fk_ltrt_lesson_type FOREIGN KEY (lesson_type_id) REFERENCES lesson_type ON DELETE CASCADE,
    CONSTRAINT fk_ltrt_room_type   FOREIGN KEY (room_type_id)   REFERENCES room_type,
    CONSTRAINT ck_ltrt_priority CHECK (priority BETWEEN 1 AND 9)
);
COMMENT ON TABLE  lesson_type_room_type IS 'Допустимі типи приміщень для виду заняття (коли профільне приміщення не вимагається)';
COMMENT ON COLUMN lesson_type_room_type.priority IS '1 — найбажаніший тип приміщення';

-- ---------------------------------------------------------------------
-- Циклові комісії, посади, викладачі
-- ---------------------------------------------------------------------
CREATE TABLE cycle_commission (
    id               smallint      GENERATED ALWAYS AS IDENTITY,
    name             nonempty_text NOT NULL,
    head_teacher_id  integer,
    CONSTRAINT pk_cycle_commission PRIMARY KEY (id),
    CONSTRAINT uq_cycle_commission_name UNIQUE (name)
);
COMMENT ON TABLE  cycle_commission IS 'Циклова комісія (аналог кафедри в коледжі)';
COMMENT ON COLUMN cycle_commission.head_teacher_id IS 'Голова комісії — обов''язково член цієї ж комісії (складений FK)';

CREATE TABLE staff_position (
    id    smallint      GENERATED ALWAYS AS IDENTITY,
    name  nonempty_text NOT NULL,
    CONSTRAINT pk_staff_position PRIMARY KEY (id),
    CONSTRAINT uq_staff_position_name UNIQUE (name)
);
COMMENT ON TABLE staff_position IS 'Посада педагогічного працівника';

CREATE TYPE qualification_category AS ENUM ('specialist', 'second', 'first', 'higher');
COMMENT ON TYPE qualification_category IS 'Кваліфікаційна категорія: спеціаліст, ІІ, І, вища';

CREATE TABLE teacher (
    id             integer                GENERATED ALWAYS AS IDENTITY,
    last_name      person_name            NOT NULL,
    first_name     person_name            NOT NULL,
    patronymic     person_name,
    commission_id  smallint               NOT NULL,
    position_id    smallint               NOT NULL,
    category       qualification_category NOT NULL DEFAULT 'specialist',
    rate           numeric(3,2)           NOT NULL DEFAULT 1.00,
    hired_on       date                   NOT NULL,
    dismissed_on   date,
    email          email_address,
    phone          phone_ua,
    office_id      smallint,
    -- STORED, а не VIRTUAL: у PostgreSQL 18 віртуальні генеровані колонки ще не підтримують
    -- вирази над користувацькими типами (тут — домен person_name).
    full_name      text GENERATED ALWAYS AS (
                       last_name || ' ' || first_name || coalesce(' ' || patronymic, '')) STORED,
    short_name     text GENERATED ALWAYS AS (
                       last_name || ' ' || left(first_name, 1) || '.'
                       || coalesce(' ' || left(patronymic, 1) || '.', '')) STORED,
    CONSTRAINT pk_teacher PRIMARY KEY (id),
    CONSTRAINT fk_teacher_commission FOREIGN KEY (commission_id) REFERENCES cycle_commission,
    CONSTRAINT fk_teacher_position   FOREIGN KEY (position_id)   REFERENCES staff_position,
    CONSTRAINT uq_teacher_commission UNIQUE (id, commission_id),
    CONSTRAINT uq_teacher_email      UNIQUE (email),
    CONSTRAINT ck_teacher_rate       CHECK (rate BETWEEN 0.25 AND 1.50 AND rate * 4 = trunc(rate * 4)),
    CONSTRAINT ck_teacher_employment CHECK (dismissed_on IS NULL OR dismissed_on >= hired_on)
);
CREATE INDEX ix_teacher_commission ON teacher (commission_id);
COMMENT ON TABLE  teacher IS 'Педагогічний працівник (викладач)';
COMMENT ON COLUMN teacher.rate         IS 'Ставка (0,25 … 1,5 з кроком 0,25); норма навантаження = rate × policy.hours_per_rate';
COMMENT ON COLUMN teacher.hired_on     IS 'Дата прийняття на роботу';
COMMENT ON COLUMN teacher.dismissed_on IS 'Дата звільнення (NULL — працює)';
COMMENT ON COLUMN teacher.email        IS 'Службова пошта (бачать усі ролі, крім публічного перегляду)';
COMMENT ON COLUMN teacher.phone        IS 'Телефон (лише навчальна частина й колеги-викладачі)';
COMMENT ON COLUMN teacher.office_id    IS 'Кабінет / лаборантська, де викладача можна знайти (FK додано після classroom)';
COMMENT ON CONSTRAINT uq_teacher_commission ON teacher IS 'Ціль складеного FK "голова комісії — член комісії"';

-- Голова комісії має бути членом цієї ж комісії: (head_teacher_id, id) -> teacher (id, commission_id).
-- Відкладене обмеження дозволяє в одній транзакції перевести голову в іншу комісію й призначити нового.
ALTER TABLE cycle_commission
    ADD CONSTRAINT fk_commission_head FOREIGN KEY (head_teacher_id, id)
        REFERENCES teacher (id, commission_id)
        DEFERRABLE INITIALLY IMMEDIATE;

-- ---------------------------------------------------------------------
-- Спеціальності, групи, підгрупи
-- ---------------------------------------------------------------------
CREATE TABLE specialty (
    id    smallint      GENERATED ALWAYS AS IDENTITY,
    code  text          NOT NULL,
    name  nonempty_text NOT NULL,
    abbr  text          NOT NULL,
    CONSTRAINT pk_specialty PRIMARY KEY (id),
    CONSTRAINT uq_specialty_code UNIQUE (code),
    CONSTRAINT uq_specialty_name UNIQUE (name),
    CONSTRAINT uq_specialty_abbr UNIQUE (abbr),
    CONSTRAINT ck_specialty_code CHECK (code ~ '^[0-9]{3}$'),
    CONSTRAINT ck_specialty_abbr CHECK (abbr ~ '^[А-ЩЬЮЯҐЄІЇ]{1,4}$')
);
COMMENT ON TABLE  specialty IS 'Спеціальність підготовки';
COMMENT ON COLUMN specialty.abbr IS 'Абревіатура в шифрі групи (КІ у "4КІ1")';

CREATE TABLE study_group (
    id                  integer  GENERATED ALWAYS AS IDENTITY,
    specialty_id        smallint NOT NULL,
    admission_year      smallint NOT NULL,
    group_no            smallint NOT NULL,
    study_years         smallint NOT NULL DEFAULT 4,
    students_count      smallint NOT NULL,
    curator_teacher_id  integer,
    CONSTRAINT pk_study_group PRIMARY KEY (id),
    CONSTRAINT fk_group_specialty FOREIGN KEY (specialty_id) REFERENCES specialty,
    CONSTRAINT fk_group_curator   FOREIGN KEY (curator_teacher_id) REFERENCES teacher ON DELETE SET NULL,
    CONSTRAINT uq_study_group UNIQUE (specialty_id, admission_year, group_no),
    CONSTRAINT ck_group_admission_year CHECK (admission_year BETWEEN 2000 AND 2100),
    CONSTRAINT ck_group_no             CHECK (group_no BETWEEN 1 AND 9),
    CONSTRAINT ck_group_study_years    CHECK (study_years BETWEEN 1 AND 4),
    CONSTRAINT ck_group_students       CHECK (students_count BETWEEN 1 AND 40)
);
CREATE INDEX ix_group_curator ON study_group (curator_teacher_id);
COMMENT ON TABLE  study_group IS 'Академічна група. Шифр (напр. 4КІ1) НЕ зберігається: курс змінюється щороку, тому шифр обчислюється у v_group_year';
COMMENT ON COLUMN study_group.admission_year IS 'Рік вступу (набору)';
COMMENT ON COLUMN study_group.group_no       IS 'Порядковий номер групи в наборі спеціальності';

CREATE TABLE subgroup (
    group_id        integer  NOT NULL,
    subgroup_no     smallint NOT NULL,
    students_count  smallint NOT NULL,
    CONSTRAINT pk_subgroup PRIMARY KEY (group_id, subgroup_no),
    CONSTRAINT fk_subgroup_group FOREIGN KEY (group_id) REFERENCES study_group ON DELETE CASCADE,
    CONSTRAINT ck_subgroup_no       CHECK (subgroup_no IN (1, 2)),
    CONSTRAINT ck_subgroup_students CHECK (students_count > 0)
);
COMMENT ON TABLE subgroup IS 'Підгрупа (рівно 0 або 2 на групу; сума студентів = студентам групи — відкладений тригер-обмеження)';

-- Контингент: поіменний список студентів групи. study_group.students_count лишається плановою
-- чисельністю (місткість аудиторій, поділ на підгрупи); генератор створює рівно стільки студентів.
CREATE TABLE student (
    id              integer       GENERATED ALWAYS AS IDENTITY,
    group_id        integer       NOT NULL,
    subgroup_no     smallint,
    last_name       person_name   NOT NULL,
    first_name      person_name   NOT NULL,
    patronymic      person_name,
    record_book_no  text          NOT NULL,
    birth_date      date          NOT NULL,
    email           email_address,
    phone           phone_ua,
    full_name       text GENERATED ALWAYS AS (
                        last_name || ' ' || first_name || coalesce(' ' || patronymic, '')) STORED,
    short_name      text GENERATED ALWAYS AS (
                        last_name || ' ' || left(first_name, 1) || '.'
                        || coalesce(' ' || left(patronymic, 1) || '.', '')) STORED,
    CONSTRAINT pk_student PRIMARY KEY (id),
    CONSTRAINT fk_student_group FOREIGN KEY (group_id) REFERENCES study_group ON DELETE CASCADE,
    -- підгрупа — лише своєї групи; видалення поділу на підгрупи обнуляє тільки номер (PostgreSQL 15+)
    CONSTRAINT fk_student_subgroup FOREIGN KEY (group_id, subgroup_no) REFERENCES subgroup
        ON DELETE SET NULL (subgroup_no),
    CONSTRAINT uq_student_record_book UNIQUE (record_book_no),
    CONSTRAINT uq_student_email       UNIQUE (email),
    CONSTRAINT uq_student_group       UNIQUE (id, group_id),
    CONSTRAINT ck_student_record_book CHECK (record_book_no ~ '^[0-9]{2}-[0-9]{5}$'),
    CONSTRAINT ck_student_birth_date  CHECK (birth_date BETWEEN DATE '1950-01-01' AND DATE '2020-12-31')
);
CREATE INDEX ix_student_group ON student (group_id, last_name, first_name);
COMMENT ON TABLE  student IS 'Студент (контингент групи): ПІБ, залікова книжка, мінімальні контакти';
COMMENT ON COLUMN student.record_book_no IS 'Номер залікової книжки: РР-ННННН (рік вступу й порядковий номер)';
COMMENT ON COLUMN student.subgroup_no    IS 'Підгрупа (лише якщо група поділена; складений FK на subgroup)';
COMMENT ON CONSTRAINT uq_student_group ON student IS 'Ціль складеного FK app_user (student_id, group_id): обліковий запис студента — у його ж групі';

-- ---------------------------------------------------------------------
-- Дисципліни та аудиторний фонд
-- ---------------------------------------------------------------------
CREATE TABLE discipline (
    id                    integer       GENERATED ALWAYS AS IDENTITY,
    name                  nonempty_text NOT NULL,
    short_name            text,
    commission_id         smallint      NOT NULL,
    profile_room_type_id  smallint,
    CONSTRAINT pk_discipline PRIMARY KEY (id),
    CONSTRAINT fk_discipline_commission   FOREIGN KEY (commission_id)        REFERENCES cycle_commission,
    CONSTRAINT fk_discipline_profile_room FOREIGN KEY (profile_room_type_id) REFERENCES room_type,
    CONSTRAINT uq_discipline_name UNIQUE (name),
    CONSTRAINT ck_discipline_short_name
        CHECK (short_name IS NULL OR (length(short_name) BETWEEN 2 AND 24 AND short_name = btrim(short_name)))
);
CREATE INDEX ix_discipline_commission ON discipline (commission_id);
COMMENT ON TABLE  discipline IS 'Навчальна дисципліна, закріплена за цикловою комісією';
COMMENT ON COLUMN discipline.profile_room_type_id IS 'Профільне приміщення для практичних/лабораторних (спортзал, комп. клас, лабораторія)';

CREATE TABLE classroom (
    id            smallint GENERATED ALWAYS AS IDENTITY,
    building      smallint NOT NULL,
    room_no       text     NOT NULL,
    room_type_id  smallint NOT NULL,
    capacity      smallint NOT NULL,
    title         text,
    CONSTRAINT pk_classroom PRIMARY KEY (id),
    CONSTRAINT fk_classroom_type FOREIGN KEY (room_type_id) REFERENCES room_type,
    CONSTRAINT uq_classroom UNIQUE (building, room_no),
    CONSTRAINT ck_classroom_building CHECK (building BETWEEN 1 AND 9),
    CONSTRAINT ck_classroom_room_no  CHECK (room_no ~ '^[0-9]{1,4}[а-я]?$'),
    CONSTRAINT ck_classroom_capacity CHECK (capacity BETWEEN 1 AND 300)
);
COMMENT ON TABLE classroom IS 'Аудиторія (приміщення) коледжу';

ALTER TABLE teacher ADD CONSTRAINT fk_teacher_office FOREIGN KEY (office_id) REFERENCES classroom ON DELETE SET NULL;
CREATE INDEX ix_teacher_office ON teacher (office_id);

-- ---------------------------------------------------------------------
-- Календар: навчальні роки, семестри, тижні, розклад дзвінків
-- ---------------------------------------------------------------------
CREATE TABLE academic_year (
    id          smallint GENERATED ALWAYS AS IDENTITY,
    start_year  smallint NOT NULL,
    starts_on   date     NOT NULL,
    ends_on     date     NOT NULL,
    name        text GENERATED ALWAYS AS (start_year::text || '/' || (start_year + 1)::text) VIRTUAL,
    CONSTRAINT pk_academic_year PRIMARY KEY (id),
    CONSTRAINT uq_academic_year UNIQUE (start_year),
    CONSTRAINT ck_academic_year_start CHECK (start_year BETWEEN 2000 AND 2100),
    CONSTRAINT ck_academic_year_dates CHECK (
        starts_on < ends_on
        AND extract(year FROM starts_on) = start_year
        AND ends_on < starts_on + 366),
    CONSTRAINT ex_academic_year_overlap EXCLUDE USING gist (daterange(starts_on, ends_on, '[]') WITH &&)
);
COMMENT ON TABLE academic_year IS 'Навчальний рік; роки не перетинаються (EXCLUDE за діапазоном дат)';

CREATE TABLE semester (
    id                smallint GENERATED ALWAYS AS IDENTITY,
    academic_year_id  smallint NOT NULL,
    term              smallint NOT NULL,
    starts_on         date     NOT NULL,
    ends_on           date     NOT NULL,
    CONSTRAINT pk_semester PRIMARY KEY (id),
    CONSTRAINT fk_semester_year FOREIGN KEY (academic_year_id) REFERENCES academic_year ON DELETE CASCADE,
    CONSTRAINT uq_semester UNIQUE (academic_year_id, term),
    CONSTRAINT ck_semester_term   CHECK (term IN (1, 2)),
    CONSTRAINT ck_semester_monday CHECK (extract(isodow FROM starts_on) = 1),
    CONSTRAINT ck_semester_dates  CHECK (starts_on < ends_on),
    CONSTRAINT ex_semester_overlap EXCLUDE USING gist (daterange(starts_on, ends_on, '[]') WITH &&)
);
COMMENT ON TABLE semester IS 'Семестр (починається з понеділка, лежить у межах навчального року — тригер)';

CREATE TABLE study_week (
    semester_id  smallint NOT NULL,
    week_no      smallint NOT NULL,
    is_teaching  boolean  NOT NULL DEFAULT true,
    parity       smallint GENERATED ALWAYS AS ((2 - week_no % 2)::smallint) VIRTUAL,
    CONSTRAINT pk_study_week PRIMARY KEY (semester_id, week_no),
    CONSTRAINT fk_study_week_semester FOREIGN KEY (semester_id) REFERENCES semester ON DELETE CASCADE,
    CONSTRAINT ck_study_week_no CHECK (week_no BETWEEN 1 AND 30)
);
COMMENT ON TABLE  study_week IS 'Тиждень семестру. Дата понеділка НЕ зберігається (= semester.starts_on + 7·(week_no−1)), щоб не порушувати 3НФ';
COMMENT ON COLUMN study_week.is_teaching IS 'Навчальний тиждень (false — сесія, практика, канікули)';
COMMENT ON COLUMN study_week.parity      IS '1 — чисельник, 2 — знаменник (обчислюється)';

CREATE TABLE pair_slot (
    pair_no    smallint NOT NULL,
    starts_at  time     NOT NULL,
    ends_at    time     NOT NULL,
    CONSTRAINT pk_pair_slot PRIMARY KEY (pair_no),
    CONSTRAINT ck_pair_slot_no   CHECK (pair_no BETWEEN 1 AND 8),
    CONSTRAINT ck_pair_slot_time CHECK (starts_at < ends_at),
    CONSTRAINT ex_pair_slot_overlap EXCLUDE USING gist (time_range(starts_at, ends_at) WITH &&)
);
COMMENT ON TABLE pair_slot IS 'Розклад дзвінків; пари не перетинаються в часі (EXCLUDE за власним range-типом)';

-- ---------------------------------------------------------------------
-- Фото осіб: окремі таблиці 1:1, щоб великі значення bytea не читалися разом з основними рядками.
-- Тип — за білим списком, а вміст має починатися з сигнатури цього формату («магічні байти»):
-- під виглядом фото не збережеш довільний файл. Розмір — до 512 КБ (браузер стискає перед завантаженням).
-- ---------------------------------------------------------------------
CREATE TABLE teacher_photo (
    teacher_id    integer     NOT NULL,
    content_type  text        NOT NULL,
    content       bytea       NOT NULL,
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT pk_teacher_photo PRIMARY KEY (teacher_id),
    CONSTRAINT fk_teacher_photo_teacher FOREIGN KEY (teacher_id) REFERENCES teacher ON DELETE CASCADE,
    CONSTRAINT ck_teacher_photo_size CHECK (octet_length(content) BETWEEN 100 AND 524288),
    CONSTRAINT ck_teacher_photo_type CHECK (
        (content_type = 'image/jpeg' AND substring(content FROM 1 FOR 3) = '\xffd8ff'::bytea)
        OR (content_type = 'image/png' AND substring(content FROM 1 FOR 8) = '\x89504e470d0a1a0a'::bytea)
        OR (content_type = 'image/webp' AND substring(content FROM 1 FOR 4) = '\x52494646'::bytea
                                        AND substring(content FROM 9 FOR 4) = '\x57454250'::bytea))
);
COMMENT ON TABLE teacher_photo IS 'Фото викладача (JPEG / PNG / WebP до 512 КБ; тип перевіряється за сигнатурою вмісту)';

CREATE TABLE student_photo (
    student_id    integer     NOT NULL,
    content_type  text        NOT NULL,
    content       bytea       NOT NULL,
    updated_at    timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT pk_student_photo PRIMARY KEY (student_id),
    CONSTRAINT fk_student_photo_student FOREIGN KEY (student_id) REFERENCES student ON DELETE CASCADE,
    CONSTRAINT ck_student_photo_size CHECK (octet_length(content) BETWEEN 100 AND 524288),
    CONSTRAINT ck_student_photo_type CHECK (
        (content_type = 'image/jpeg' AND substring(content FROM 1 FOR 3) = '\xffd8ff'::bytea)
        OR (content_type = 'image/png' AND substring(content FROM 1 FOR 8) = '\x89504e470d0a1a0a'::bytea)
        OR (content_type = 'image/webp' AND substring(content FROM 1 FOR 4) = '\x52494646'::bytea
                                        AND substring(content FROM 9 FOR 4) = '\x57454250'::bytea))
);
COMMENT ON TABLE student_photo IS 'Фото студента (ті самі правила, що й для викладача)';
