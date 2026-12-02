-- Q6. Варіант 2 — «множинний» запит через з'єднання з таблицею годин семестру,
--     записаною наївно: CROSS JOIN VALUES + умова weeks @> parity.
--   ПАСТКА: планувальник не вміє оцінити селективність «діапазон @> обчислюваний вираз»
--   і вважає, що підзапит поверне 1 рядок (фактично 78). Через це він будує план від
--   «маленького» підзапиту: вкладені цикли по ВСІХ 94 тис. слотах усіх років і лише в кінці
--   відкидає чужі роки (rows=0.08, loops=94003). Множинний запит повільніший за функцію!
WITH week_hours AS (
    SELECT w.semester_id,
           r.weeks,
           (SELECT hours_per_pair FROM timetable.policy) * count(*)::integer AS hours
    FROM timetable.study_week w
    CROSS JOIN (VALUES (int4range(1, 3)), (int4range(1, 2)), (int4range(2, 3))) AS r(weeks)
    WHERE w.is_teaching
      AND r.weeks @> w.parity::integer
    GROUP BY w.semester_id, r.weeks
)
SELECT sl.teacher_id,
       sum(h.hours) AS timetable_hours
FROM timetable.schedule_slot sl
JOIN timetable.semester s      ON s.id = sl.semester_id
JOIN timetable.academic_year y ON y.id = s.academic_year_id
JOIN week_hours h              ON h.semester_id = sl.semester_id AND h.weeks = sl.weeks
WHERE y.start_year = :year
GROUP BY sl.teacher_id
ORDER BY timetable_hours DESC, sl.teacher_id;
