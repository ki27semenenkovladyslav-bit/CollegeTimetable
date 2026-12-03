-- Q9. Річне навантаження ОДНОГО викладача за всі роки (блок «Моє навантаження» кабінету).
-- Варіант 2 — тіло представлення v_my_load (75_app.sql) з явним викладачем:
--   * кожен показник — окремий LATERAL-підзапит, параметризований викладачем, тож БД
--     спускається індексами лише до ЙОГО даних: закріплення (ix_wa_teacher_semester), слоти
--     (ex_slot_teacher), заняття власних слотів (uq_occurrence) і заміни (ix_occurrence_substitute);
--   * «проведено» = власні проведені пари + заміни — дві вибіркові умови замість
--     групування за виразом coalesce(…) по всьому журналу.
--   Результат збігається з v_teacher_load (перевіряє SQL-тест «v_my_load узгоджено з v_teacher_load»).
SELECT t.id AS teacher_id, a.academic_year_id,
       round(t.rate * p.hours_per_rate)::integer AS norm_hours,
       a.assigned_hours, a.classroom_hours, a.other_hours,
       coalesce(tt.timetable_hours, 0) AS timetable_hours,
       ((coalesce(own.n, 0) + coalesce(sub.n, 0)) * p.hours_per_pair)::integer AS conducted_hours,
       round(100.0 * a.assigned_hours / (t.rate * p.hours_per_rate), 1) AS load_pct,
       CASE WHEN a.assigned_hours > p.hard_limit_hours        THEN 'понад граничне'
            WHEN a.assigned_hours > t.rate * p.hours_per_rate THEN 'перевищення норми'
            ELSE 'у межах норми' END AS load_status
FROM timetable.teacher t
CROSS JOIN timetable.policy p
JOIN LATERAL (
    SELECT s.academic_year_id,
           sum(w.hours)::integer                                                 AS assigned_hours,
           coalesce(sum(w.hours) FILTER (WHERE lt.is_scheduled), 0)::integer     AS classroom_hours,
           coalesce(sum(w.hours) FILTER (WHERE NOT lt.is_scheduled), 0)::integer AS other_hours
    FROM timetable.workload_assignment w
    JOIN timetable.semester s         ON s.id = w.semester_id
    JOIN timetable.curriculum_item ci ON ci.id = w.curriculum_item_id
    JOIN timetable.lesson_type lt     ON lt.id = ci.lesson_type_id
    WHERE w.teacher_id = t.id
    GROUP BY s.academic_year_id
) a ON true
LEFT JOIN LATERAL (
    SELECT sum(p.hours_per_pair * timetable.fn_teaching_weeks(sl.weeks, tw.odd_weeks, tw.even_weeks))::integer AS timetable_hours
    FROM timetable.schedule_slot sl
    JOIN timetable.semester s                   ON s.id = sl.semester_id
    JOIN timetable.v_semester_teaching_weeks tw ON tw.semester_id = sl.semester_id
    WHERE sl.teacher_id = t.id AND s.academic_year_id = a.academic_year_id
) tt ON true
LEFT JOIN LATERAL (
    SELECT count(*) AS n
    FROM timetable.schedule_slot sl
    JOIN timetable.semester s          ON s.id = sl.semester_id
    JOIN timetable.lesson_occurrence o ON o.slot_id = sl.id
    WHERE sl.teacher_id = t.id AND s.academic_year_id = a.academic_year_id AND o.status = 'conducted'
) own ON true
LEFT JOIN LATERAL (
    SELECT count(*) AS n
    FROM timetable.lesson_occurrence o
    JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
    JOIN timetable.semester s       ON s.id = sl.semester_id
    WHERE o.substitute_teacher_id = t.id AND s.academic_year_id = a.academic_year_id
) sub ON true
WHERE t.id = (SELECT id FROM timetable.teacher WHERE full_name = :'q8_teacher')
ORDER BY a.academic_year_id
