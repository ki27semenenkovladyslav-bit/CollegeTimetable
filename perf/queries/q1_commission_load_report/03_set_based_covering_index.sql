-- Q1. Варіант 3 — той самий множинний запит + покривний індекс за датою заняття
--     (03_set_based_covering_index.up.sql). Усі потрібні колонки журналу є в індексі
--     (INCLUDE), тому PostgreSQL читає лише ~1/13 індексу замість усієї таблиці:
--     Index Only Scan, Heap Fetches = 0 (карта видимості актуальна після VACUUM).
WITH year_hours AS (
    SELECT w.teacher_id, sum(w.hours) AS assigned_hours
    FROM timetable.workload_assignment w
    JOIN timetable.semester s      ON s.id = w.semester_id
    JOIN timetable.academic_year y ON y.id = s.academic_year_id
    WHERE y.start_year = :year
    GROUP BY w.teacher_id
), fact AS (
    SELECT coalesce(o.substitute_teacher_id, sl.teacher_id) AS teacher_id,
           count(*) * 2                                     AS conducted_hours
    FROM timetable.lesson_occurrence o
    JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
    WHERE o.lesson_date >= :'d_from'
      AND o.lesson_date <  :'d_to'
      AND o.status IN ('conducted', 'replaced')
    GROUP BY 1
)
SELECT t.id,
       t.short_name,
       t.rate,
       yh.assigned_hours,
       coalesce(f.conducted_hours, 0) AS conducted_hours
FROM timetable.teacher t
JOIN timetable.cycle_commission c ON c.id = t.commission_id
LEFT JOIN year_hours yh ON yh.teacher_id = t.id
LEFT JOIN fact f        ON f.teacher_id = t.id
WHERE c.name = :'commission'
  AND t.hired_on <= make_date(:year, 9, 1)
  AND (t.dismissed_on IS NULL OR t.dismissed_on >= make_date(:year + 1, 6, 30))
ORDER BY t.short_name;
