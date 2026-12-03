-- =====================================================================
-- 70. Представлення (VIEW) для звітів і вебінтерфейсу
-- =====================================================================

-- Викладачі з довідковими підписами
CREATE VIEW v_teacher AS
SELECT t.id,
       t.full_name,
       t.short_name,
       t.commission_id,
       c.name                                                   AS commission,
       p.name                                                   AS position,
       t.category,
       fn_category_name(t.category)                             AS category_name,
       t.rate,
       t.hired_on,
       t.dismissed_on,
       (t.dismissed_on IS NULL OR t.dismissed_on >= current_date) AS is_active,
       coalesce(c.head_teacher_id = t.id, false)                AS is_commission_head
FROM teacher t
JOIN cycle_commission c ON c.id = t.commission_id
JOIN staff_position p   ON p.id = t.position_id;
COMMENT ON VIEW v_teacher IS 'Викладачі з назвами комісії, посади, категорії та ознакою активності';

-- Групи в кожному навчальному році, у якому вони навчаються (курс і шифр обчислюються)
CREATE VIEW v_group_year AS
SELECT g.id                                                         AS group_id,
       y.id                                                         AS academic_year_id,
       y.start_year,
       y.name                                                       AS academic_year,
       y.start_year - g.admission_year + 1                          AS course_no,
       (y.start_year - g.admission_year + 1)::text || sp.abbr || g.group_no::text AS group_code,
       sp.id                                                        AS specialty_id,
       sp.code                                                      AS specialty_code,
       sp.name                                                      AS specialty,
       g.students_count,
       g.curator_teacher_id
FROM study_group g
JOIN specialty sp     ON sp.id = g.specialty_id
JOIN academic_year y  ON y.start_year BETWEEN g.admission_year AND g.admission_year + g.study_years - 1;
COMMENT ON VIEW v_group_year IS 'Група × навчальний рік: курс і шифр групи (напр. 4КІ1) для цього року';

-- Лічильники навчальних тижнів семестру: непарні (чисельник) і парні (знаменник).
-- Множинна альтернатива fn_slot_hours: з'єднання за СКАЛЯРНИМ ключем semester_id, а кількість
-- тижнів слоту — вбудовувана функція fn_teaching_weeks(weeks, odd, even).
-- Пастки, які обходить ця форма (див. perf/queries/q6_*):
--   * "CROSS JOIN VALUES … WHERE weeks @> parity" планувальник оцінює в 1 рядок → вкладені цикли;
--   * з'єднання за колонкою-діапазоном (weeks = weeks) теж погано оцінюється.
CREATE VIEW v_semester_teaching_weeks AS
SELECT w.semester_id,
       count(*) FILTER (WHERE w.week_no % 2 = 1)::integer AS odd_weeks,
       count(*) FILTER (WHERE w.week_no % 2 = 0)::integer AS even_weeks
FROM study_week w
WHERE w.is_teaching
GROUP BY w.semester_id;
COMMENT ON VIEW v_semester_teaching_weeks IS 'Кількість навчальних тижнів семестру: непарних (чисельник) і парних (знаменник)';

-- Години одного слоту для кожного варіанта тижнів у семестрі (для звітів і довідки)
CREATE VIEW v_semester_week_hours AS
SELECT c.semester_id,
       r.weeks,
       (SELECT hours_per_pair FROM policy) * fn_teaching_weeks(r.weeks, c.odd_weeks, c.even_weeks) AS hours
FROM v_semester_teaching_weeks c
CROSS JOIN (VALUES (int4range(1, 3)), (int4range(1, 2)), (int4range(2, 3))) AS r(weeks);
COMMENT ON VIEW v_semester_week_hours IS 'Скільки годин дає слот (щотижня / чисельник / знаменник) у кожному семестрі';

-- Покриття навчального плану навантаженням і розкладом
CREATE VIEW v_curriculum_coverage AS
SELECT ci.id                                                   AS curriculum_item_id,
       ci.semester_id,
       s.academic_year_id,
       ci.group_id,
       gy.group_code,
       d.name                                                  AS discipline,
       lt.name                                                 AS lesson_type,
       lt.is_scheduled,
       ci.hours                                                AS plan_hours,
       ci.by_subgroups,
       ci.hours * CASE WHEN ci.by_subgroups THEN 2 ELSE 1 END  AS teacher_hours_needed,
       coalesce(a.assigned, 0)                                 AS assigned_hours,
       ci.hours * CASE WHEN ci.by_subgroups THEN 2 ELSE 1 END
           - coalesce(a.assigned, 0)                           AS unassigned_hours,
       coalesce(sh.scheduled, 0)                               AS scheduled_hours
FROM curriculum_item ci
JOIN semester s       ON s.id = ci.semester_id
JOIN v_group_year gy  ON gy.group_id = ci.group_id AND gy.academic_year_id = s.academic_year_id
JOIN discipline d     ON d.id = ci.discipline_id
JOIN lesson_type lt   ON lt.id = ci.lesson_type_id
LEFT JOIN LATERAL (
    SELECT sum(wa.hours)::integer AS assigned
    FROM workload_assignment wa
    WHERE wa.curriculum_item_id = ci.id
) a ON true
LEFT JOIN LATERAL (
    SELECT sum(p.hours_per_pair * fn_teaching_weeks(sl.weeks, tw.odd_weeks, tw.even_weeks))::integer AS scheduled
    FROM workload_assignment wa
    JOIN schedule_slot sl              ON sl.workload_id = wa.id
    JOIN v_semester_teaching_weeks tw  ON tw.semester_id = sl.semester_id
    CROSS JOIN policy p
    WHERE wa.curriculum_item_id = ci.id
) sh ON true;
COMMENT ON VIEW v_curriculum_coverage IS 'План vs розподілене навантаження vs години, поставлені в розклад';

-- Річне навантаження викладачів: норма, розподілено, у розкладі, фактично проведено
CREATE VIEW v_teacher_load AS
WITH assigned AS (
    SELECT w.teacher_id,
           s.academic_year_id,
           sum(w.hours)::integer                                   AS assigned_hours,
           coalesce(sum(w.hours) FILTER (WHERE lt.is_scheduled), 0)::integer     AS classroom_hours,
           coalesce(sum(w.hours) FILTER (WHERE NOT lt.is_scheduled), 0)::integer AS other_hours
    FROM workload_assignment w
    JOIN semester s         ON s.id = w.semester_id
    JOIN curriculum_item ci ON ci.id = w.curriculum_item_id
    JOIN lesson_type lt     ON lt.id = ci.lesson_type_id
    GROUP BY w.teacher_id, s.academic_year_id
), in_timetable AS (
    SELECT sl.teacher_id,
           s.academic_year_id,
           sum(p.hours_per_pair * fn_teaching_weeks(sl.weeks, tw.odd_weeks, tw.even_weeks))::integer AS timetable_hours
    FROM schedule_slot sl
    JOIN semester s                    ON s.id = sl.semester_id
    JOIN v_semester_teaching_weeks tw  ON tw.semester_id = sl.semester_id
    CROSS JOIN policy p
    GROUP BY sl.teacher_id, s.academic_year_id
), fact AS (
    SELECT coalesce(o.substitute_teacher_id, sl.teacher_id) AS teacher_id,
           s.academic_year_id,
           (count(*) * (SELECT hours_per_pair FROM policy))::integer AS conducted_hours
    FROM lesson_occurrence o
    JOIN schedule_slot sl ON sl.id = o.slot_id
    JOIN semester s       ON s.id = sl.semester_id
    WHERE o.status IN ('conducted', 'replaced')
    GROUP BY 1, 2
)
SELECT t.id                                        AS teacher_id,
       t.short_name,
       t.commission_id,
       y.id                                        AS academic_year_id,
       y.name                                      AS academic_year,
       t.rate,
       round(t.rate * p.hours_per_rate)::integer   AS norm_hours,
       p.hard_limit_hours,
       a.assigned_hours,
       a.classroom_hours,
       a.other_hours,
       coalesce(tt.timetable_hours, 0)             AS timetable_hours,
       coalesce(f.conducted_hours, 0)              AS conducted_hours,
       round(100.0 * a.assigned_hours / (t.rate * p.hours_per_rate), 1) AS load_pct,
       CASE WHEN a.assigned_hours > p.hard_limit_hours           THEN 'понад граничне'
            WHEN a.assigned_hours > t.rate * p.hours_per_rate    THEN 'перевищення норми'
            ELSE 'у межах норми' END               AS load_status
FROM assigned a
JOIN teacher t        ON t.id = a.teacher_id
JOIN academic_year y  ON y.id = a.academic_year_id
CROSS JOIN policy p
LEFT JOIN in_timetable tt ON tt.teacher_id = a.teacher_id AND tt.academic_year_id = a.academic_year_id
LEFT JOIN fact f          ON f.teacher_id = a.teacher_id AND f.academic_year_id = a.academic_year_id;
COMMENT ON VIEW v_teacher_load IS 'Річне педнавантаження: норма ставки, розподілено, у розкладі, фактично проведено (з урахуванням замін)';

-- Розклад у зручному для людини вигляді
CREATE VIEW v_timetable AS
SELECT sl.id                          AS slot_id,
       sl.semester_id,
       s.academic_year_id,
       s.term,
       sl.day_of_week,
       fn_day_name(sl.day_of_week)    AS day_name,
       sl.pair_no,
       ps.starts_at,
       ps.ends_at,
       sl.weeks,
       sl.week_kind,
       sl.group_id,
       gy.group_code,
       wa.subgroup_no,
       ci.discipline_id,
       d.name                         AS discipline,
       coalesce(d.short_name, d.name) AS discipline_short,
       lt.code                        AS lesson_type_code,
       lt.name                        AS lesson_type,
       sl.teacher_id,
       t.short_name                   AS teacher,
       sl.classroom_id,
       r.building::text || '-' || r.room_no AS classroom
FROM schedule_slot sl
JOIN semester s              ON s.id = sl.semester_id
JOIN workload_assignment wa  ON wa.id = sl.workload_id
JOIN curriculum_item ci      ON ci.id = wa.curriculum_item_id
JOIN discipline d            ON d.id = ci.discipline_id
JOIN lesson_type lt          ON lt.id = ci.lesson_type_id
JOIN teacher t               ON t.id = sl.teacher_id
JOIN classroom r             ON r.id = sl.classroom_id
JOIN pair_slot ps            ON ps.pair_no = sl.pair_no
JOIN v_group_year gy         ON gy.group_id = sl.group_id AND gy.academic_year_id = s.academic_year_id;
COMMENT ON VIEW v_timetable IS 'Розклад: день, пара, час, тиждень, група, дисципліна, викладач, аудиторія';

-- Журнал занять із фактичним викладачем
CREATE VIEW v_occurrence AS
SELECT o.id,
       o.lesson_date,
       o.status,
       fn_status_name(o.status)                         AS status_name,
       sl.pair_no,
       sl.group_id,
       sl.classroom_id,
       sl.teacher_id                                    AS planned_teacher_id,
       coalesce(o.substitute_teacher_id, sl.teacher_id) AS actual_teacher_id,
       o.substitute_teacher_id,
       sl.workload_id,
       sl.semester_id,
       o.slot_id,
       o.note
FROM lesson_occurrence o
JOIN schedule_slot sl ON sl.id = o.slot_id;
COMMENT ON VIEW v_occurrence IS 'Журнал занять: запланований і фактичний викладач';

-- Заняття журналу в людиночитаному вигляді: тиждень студента й викладача, журнал диспетчера.
-- Публічне представлення: без приміток (note) і без годин навантаження.
CREATE VIEW v_lesson AS
SELECT o.id,
       o.lesson_date,
       o.status,
       fn_status_name(o.status)  AS status_name,
       t.slot_id,
       t.semester_id,
       t.day_of_week,
       t.pair_no,
       t.starts_at,
       t.ends_at,
       t.week_kind,
       t.group_id,
       t.group_code,
       t.subgroup_no,
       t.discipline_id,
       t.discipline,
       t.discipline_short,
       t.lesson_type_code,
       t.lesson_type,
       t.teacher_id,
       t.teacher,
       o.substitute_teacher_id,
       st.short_name             AS substitute,
       t.classroom_id,
       t.classroom,
       o.cancel_reason
FROM lesson_occurrence o
JOIN v_timetable t   ON t.slot_id = o.slot_id
LEFT JOIN teacher st ON st.id = o.substitute_teacher_id;
COMMENT ON VIEW v_lesson IS 'Заняття журналу: дата, пара, група, дисципліна, викладач і замінювач, аудиторія, статус і причина скасування (без приміток)';

-- Дисципліни групи в семестрі з викладачами — БЕЗ годин (публічне: студенти не бачать навантаження)
CREATE VIEW v_group_discipline AS
SELECT w.semester_id,
       w.group_id,
       w.subgroup_no,
       ci.discipline_id,
       d.name          AS discipline,
       lt.id           AS lesson_type_id,
       lt.code         AS lesson_type_code,
       lt.name         AS lesson_type,
       w.teacher_id,
       t.short_name    AS teacher,
       t.full_name     AS teacher_full_name
FROM workload_assignment w
JOIN curriculum_item ci ON ci.id = w.curriculum_item_id
JOIN discipline d       ON d.id = ci.discipline_id
JOIN lesson_type lt     ON lt.id = ci.lesson_type_id
JOIN teacher t          ON t.id = w.teacher_id;
COMMENT ON VIEW v_group_discipline IS 'Дисципліни групи в семестрі: вид заняття, підгрупа, викладач (без годин)';
