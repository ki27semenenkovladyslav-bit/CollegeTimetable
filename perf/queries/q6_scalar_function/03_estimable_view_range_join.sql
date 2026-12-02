-- Q6. Варіант 3 — з'єднання з представленням v_semester_week_hours, у якому кількість рядків
--     оцінюється правильно (GROUP BY semester_id × 3 = 78), АЛЕ ключ з'єднання — колонка-діапазон
--     weeks (int4range). Рівність діапазонів планувальник оцінює погано: він обирає Memoize за
--     ключем weeks, а умову семестру застосовує вже ПІСЛЯ з'єднання
--     (Rows Removed by Join Filter ≈ 180 тис.). Друга пастка тієї самої задачі.
SELECT sl.teacher_id,
       sum(h.hours) AS timetable_hours
FROM timetable.schedule_slot sl
JOIN timetable.semester s                 ON s.id = sl.semester_id
JOIN timetable.academic_year y            ON y.id = s.academic_year_id
JOIN timetable.v_semester_week_hours h    ON h.semester_id = sl.semester_id AND h.weeks = sl.weeks
WHERE y.start_year = :year
GROUP BY sl.teacher_id
ORDER BY timetable_hours DESC, sl.teacher_id;
