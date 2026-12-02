-- Q6. Скільки годин стоїть у розкладі кожного викладача за навчальний рік.
-- Варіант 1 — скалярна функція fn_slot_hours() у кожному рядку:
--   * тіло функції містить FROM і агрегат, тож PostgreSQL НЕ вбудовує (inline) її в план;
--   * внутрішній запит виконується окремо для кожного з тисяч слотів, і в EXPLAIN його не видно —
--     лише загальний час вузла агрегування (див. також pg_stat_user_functions / auto_explain).
SELECT sl.teacher_id,
       sum(timetable.fn_slot_hours(sl.semester_id, sl.weeks)) AS timetable_hours
FROM timetable.schedule_slot sl
JOIN timetable.semester s      ON s.id = sl.semester_id
JOIN timetable.academic_year y ON y.id = s.academic_year_id
WHERE y.start_year = :year
GROUP BY sl.teacher_id
ORDER BY timetable_hours DESC, sl.teacher_id;
