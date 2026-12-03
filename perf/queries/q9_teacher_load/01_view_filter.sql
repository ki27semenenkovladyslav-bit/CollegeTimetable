-- Q9. Річне навантаження ОДНОГО викладача за всі роки (блок «Моє навантаження» кабінету).
-- Варіант 1 — фільтр поверх загального звіту v_teacher_load:
--   * умова teacher_id = … проходить усередину CTE assigned / in_timetable (там це ключ групування),
--     але НЕ в CTE fact: фактичний викладач — вираз coalesce(substitute_teacher_id, teacher_id),
--     і щоб згрупувати за ним, БД агрегує ВЕСЬ журнал занять (~1,4 млн рядків, Seq Scan),
--     а потім залишає один рядок на рік — «спершу порахувати все, потім відфільтрувати».
SELECT teacher_id, academic_year_id, norm_hours, assigned_hours, classroom_hours, other_hours,
       timetable_hours, conducted_hours, load_pct, load_status
FROM timetable.v_teacher_load
WHERE teacher_id = (SELECT id FROM timetable.teacher WHERE full_name = :'q8_teacher')
ORDER BY academic_year_id
