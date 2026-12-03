-- =====================================================================
-- 30. Навчальний план і педагогічне навантаження
-- =====================================================================

-- ---------------------------------------------------------------------
-- Рядок навчального плану: скільки годин якого виду заняття з дисципліни
-- має отримати група (або кожна з її підгруп) у семестрі.
-- ---------------------------------------------------------------------
CREATE TABLE curriculum_item (
    id              integer  GENERATED ALWAYS AS IDENTITY,
    semester_id     smallint NOT NULL,
    group_id        integer  NOT NULL,
    discipline_id   integer  NOT NULL,
    lesson_type_id  smallint NOT NULL,
    hours           smallint NOT NULL,
    -- NULL на вході => значення за замовчуванням з lesson_type (тригер); NOT NULL перевіряється після BEFORE-тригера
    by_subgroups    boolean  NOT NULL,
    CONSTRAINT pk_curriculum_item PRIMARY KEY (id),
    CONSTRAINT fk_ci_semester    FOREIGN KEY (semester_id)    REFERENCES semester,
    CONSTRAINT fk_ci_group       FOREIGN KEY (group_id)       REFERENCES study_group,
    CONSTRAINT fk_ci_discipline  FOREIGN KEY (discipline_id)  REFERENCES discipline,
    CONSTRAINT fk_ci_lesson_type FOREIGN KEY (lesson_type_id) REFERENCES lesson_type,
    CONSTRAINT uq_curriculum_item UNIQUE (group_id, semester_id, discipline_id, lesson_type_id),
    -- ціль складеного FK з workload_assignment (гарантує узгодженість семестру й групи)
    CONSTRAINT uq_curriculum_item_ref UNIQUE (id, semester_id, group_id),
    CONSTRAINT ck_ci_hours CHECK (hours BETWEEN 1 AND 400)
);
CREATE INDEX ix_ci_semester   ON curriculum_item (semester_id);
CREATE INDEX ix_ci_discipline ON curriculum_item (discipline_id);
COMMENT ON TABLE  curriculum_item IS 'Рядок навчального плану групи на семестр';
COMMENT ON COLUMN curriculum_item.hours        IS 'Години за планом; при by_subgroups — години для КОЖНОЇ підгрупи';
COMMENT ON COLUMN curriculum_item.by_subgroups IS 'Заняття проводяться окремо для кожної з двох підгруп';

-- ---------------------------------------------------------------------
-- Педагогічне навантаження: хто з викладачів веде (частину) рядка плану.
-- semester_id і group_id — КОНТРОЛЬОВАНА ДЕНОРМАЛІЗАЦІЯ: значення гарантовано
-- збігаються з рядком плану завдяки складеному FK (ON UPDATE CASCADE).
-- Вони потрібні, щоб schedule_slot міг посилатися на них своїм складеним FK.
-- ---------------------------------------------------------------------
CREATE TABLE workload_assignment (
    id                  integer   GENERATED ALWAYS AS IDENTITY,
    curriculum_item_id  integer   NOT NULL,
    semester_id         smallint  NOT NULL,
    group_id            integer   NOT NULL,
    subgroup_no         smallint,
    teacher_id          integer   NOT NULL,
    hours               smallint  NOT NULL,
    -- Підгрупи як діапазон: [1,3) — вся група, [1,2) — 1-ша, [2,3) — 2-га (для EXCLUDE у розкладі)
    subgroups           int4range GENERATED ALWAYS AS (
                            CASE subgroup_no WHEN 1 THEN int4range(1, 2)
                                             WHEN 2 THEN int4range(2, 3)
                                             ELSE int4range(1, 3) END) STORED,
    CONSTRAINT pk_workload_assignment PRIMARY KEY (id),
    CONSTRAINT fk_wa_curriculum FOREIGN KEY (curriculum_item_id, semester_id, group_id)
        REFERENCES curriculum_item (id, semester_id, group_id) ON UPDATE CASCADE,
    -- підгрупа належить саме групі рядка плану (MATCH SIMPLE: NULL = вся група, перевірка не потрібна)
    CONSTRAINT fk_wa_subgroup FOREIGN KEY (group_id, subgroup_no) REFERENCES subgroup (group_id, subgroup_no),
    CONSTRAINT fk_wa_teacher  FOREIGN KEY (teacher_id) REFERENCES teacher,
    -- PostgreSQL 15+: NULLS NOT DISTINCT — "вся група" (NULL) теж унікальна
    CONSTRAINT uq_workload UNIQUE NULLS NOT DISTINCT (curriculum_item_id, subgroup_no, teacher_id),
    -- ціль складеного FK з schedule_slot
    CONSTRAINT uq_workload_slot_ref UNIQUE (id, teacher_id, group_id, semester_id, subgroups),
    CONSTRAINT ck_wa_hours CHECK (hours BETWEEN 1 AND 400)
);
-- Сума навантаження викладача за рік (тригер ліміту, звіти) — покривний індекс
CREATE INDEX ix_wa_teacher_semester ON workload_assignment (teacher_id, semester_id) INCLUDE (hours);
CREATE INDEX ix_wa_semester ON workload_assignment (semester_id);
COMMENT ON TABLE  workload_assignment IS 'Педагогічне навантаження: закріплення годин рядка плану (або підгрупи) за викладачем';

-- Розширена статистика (perf: Q11): семестр і група залежні — група навчається лише у 8 семестрах
-- із 26, тож добуток окремих вибірковостей недооцінює «план / навантаження групи в семестрі» вчетверо.
-- MCV на 10 000 значень охоплює всі ~6 тис. пар (семестр, група) — оцінка стає точною.
CREATE STATISTICS st_ci_semester_group (mcv) ON semester_id, group_id FROM curriculum_item;
ALTER STATISTICS st_ci_semester_group SET STATISTICS 10000;
COMMENT ON STATISTICS st_ci_semester_group IS 'Спільний розподіл (семестр, група) рядків навчального плану';
CREATE STATISTICS st_wa_semester_group (mcv) ON semester_id, group_id FROM workload_assignment;
ALTER STATISTICS st_wa_semester_group SET STATISTICS 10000;
COMMENT ON STATISTICS st_wa_semester_group IS 'Спільний розподіл (семестр, група) закріплень навантаження';
COMMENT ON COLUMN workload_assignment.subgroup_no IS 'NULL — заняття для всієї групи; 1 або 2 — для підгрупи';
COMMENT ON COLUMN workload_assignment.semester_id IS 'Денормалізовано з curriculum_item (узгодженість гарантує складений FK)';
COMMENT ON COLUMN workload_assignment.group_id    IS 'Денормалізовано з curriculum_item (узгодженість гарантує складений FK)';
