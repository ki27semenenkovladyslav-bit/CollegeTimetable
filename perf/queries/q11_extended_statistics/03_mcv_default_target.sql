-- Q11. Варіант 3 — список частих комбінацій MCV зі стандартним розміром (default_statistics_target = 100):
--   комбінацій (статус, дата) ~6 тис., у список вміщається 100 — оцінка лише трохи краща.
SELECT t.short_name, count(*) AS planned_lessons
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
JOIN timetable.teacher t        ON t.id = sl.teacher_id
WHERE o.status = 'planned'
  AND o.lesson_date >= :'q11_from'
GROUP BY t.short_name
ORDER BY planned_lessons DESC, t.short_name
LIMIT 20;
