-- Денормалізована «вітрина» для аналітики розкладу: нескасовані заняття з групою та парою
CREATE MATERIALIZED VIEW perf.mv_group_lessons AS
SELECT o.id AS occurrence_id, sl.group_id, o.lesson_date, sl.pair_no, sl.subgroups
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
WHERE o.status <> 'cancelled';

-- Унікальний індекс дозволяє REFRESH MATERIALIZED VIEW CONCURRENTLY (без блокування читачів)
CREATE UNIQUE INDEX ux_perf_mv_group_lessons_id ON perf.mv_group_lessons (occurrence_id);
-- Порядок колонок = PARTITION BY + ORDER BY віконної функції; subgroups — для Index Only Scan
CREATE INDEX ix_perf_mv_group_lessons ON perf.mv_group_lessons (group_id, lesson_date, pair_no) INCLUDE (subgroups);
VACUUM (ANALYZE) perf.mv_group_lessons;
