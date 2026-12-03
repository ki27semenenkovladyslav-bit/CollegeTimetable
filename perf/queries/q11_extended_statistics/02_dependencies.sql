-- Q11. Варіант 2 — статистика функціональних залежностей (dependencies): моделює рівності
--   «значення A визначає значення B», але не діапазони — умова на дату лишається незалежною,
--   оцінка майже не змінюється.
SELECT t.short_name, count(*) AS planned_lessons
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
JOIN timetable.teacher t        ON t.id = sl.teacher_id
WHERE o.status = 'planned'
  AND o.lesson_date >= :'q11_from'
GROUP BY t.short_name
ORDER BY planned_lessons DESC, t.short_name
LIMIT 20;
