-- Q11. Варіант 4 — MCV на 10 000 значень (так у схемі, 40_schedule.sql): список охоплює всі ~6 тис.
--   комбінацій, ANALYZE читає всю таблицю (вибірка 300 × 10 000 рядків) — оцінка точна, і для
--   66 тис. рядків планувальник обирає Hash Join замість 66 тис. звернень за індексом.
--   Ціна: ANALYZE журналу ~1,3 с замість ~0,2 с і ~50 КБ статистики; планування трохи довше.
SELECT t.short_name, count(*) AS planned_lessons
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
JOIN timetable.teacher t        ON t.id = sl.teacher_id
WHERE o.status = 'planned'
  AND o.lesson_date >= :'q11_from'
GROUP BY t.short_name
ORDER BY planned_lessons DESC, t.short_name
LIMIT 20;
