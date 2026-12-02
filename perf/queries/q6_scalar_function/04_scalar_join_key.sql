-- Q6. Варіант 4 — з'єднання за СКАЛЯРНИМ ключем semester_id з лічильниками навчальних тижнів
--     (v_semester_teaching_weeks, 26 рядків, оцінка точна), а кількість тижнів конкретного
--     слоту рахує fn_teaching_weeks(weeks, odd, even) — SQL-функція з одного виразу,
--     IMMUTABLE, тому планувальник ВБУДОВУЄ її в план (на відміну від fn_slot_hours).
--     Слоти навчального року знаходяться за індексом до з'єднання — читаються лише ~7 тис. рядків.
SELECT sl.teacher_id,
       sum(p.hours_per_pair * timetable.fn_teaching_weeks(sl.weeks, tw.odd_weeks, tw.even_weeks)) AS timetable_hours
FROM timetable.schedule_slot sl
JOIN timetable.semester s                     ON s.id = sl.semester_id
JOIN timetable.academic_year y                ON y.id = s.academic_year_id
JOIN timetable.v_semester_teaching_weeks tw   ON tw.semester_id = sl.semester_id
CROSS JOIN timetable.policy p
WHERE y.start_year = :year
GROUP BY sl.teacher_id
ORDER BY timetable_hours DESC, sl.teacher_id;
