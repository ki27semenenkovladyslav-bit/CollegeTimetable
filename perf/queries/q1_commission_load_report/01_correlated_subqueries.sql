-- Q1. Звіт голови циклової комісії: виконання педнавантаження викладачів за навчальний рік
--     (розподілено годин за планом vs фактично проведено з урахуванням замін).
-- Варіант 1 — «наївний» запит, як його часто генерують ORM або пишуть «в лоб»:
--   * корельовані підзапити в SELECT виконуються для КОЖНОГО викладача (SubPlan, loops = N);
--   * фактичний викладач обчислюється coalesce(...) = t.id — умова не придатна для індексу;
--   * рік фільтрується через extract(...) — вираз над колонкою теж не «sargable».
SELECT t.id,
       t.short_name,
       t.rate,
       (SELECT sum(w.hours)
        FROM timetable.workload_assignment w
        JOIN timetable.semester s      ON s.id = w.semester_id
        JOIN timetable.academic_year y ON y.id = s.academic_year_id
        WHERE w.teacher_id = t.id
          AND y.start_year = :year)                                    AS assigned_hours,
       (SELECT count(*) * 2
        FROM timetable.lesson_occurrence o
        JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
        WHERE coalesce(o.substitute_teacher_id, sl.teacher_id) = t.id
          AND o.status IN ('conducted', 'replaced')
          AND (   extract(year FROM o.lesson_date) = :year     AND extract(month FROM o.lesson_date) >= 9
               OR extract(year FROM o.lesson_date) = :year + 1 AND extract(month FROM o.lesson_date) <= 8)
       )                                                               AS conducted_hours
FROM timetable.teacher t
JOIN timetable.cycle_commission c ON c.id = t.commission_id
WHERE c.name = :'commission'
  AND t.hired_on <= make_date(:year, 9, 1)
  AND (t.dismissed_on IS NULL OR t.dismissed_on >= make_date(:year + 1, 6, 30))
ORDER BY t.short_name;
