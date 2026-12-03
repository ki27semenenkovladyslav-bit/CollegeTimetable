-- Q8. Кабінет викладача: заняття тижня — власні пари і заміни, які він проводить.
-- Варіант 3 — переписаний запит (так його виконує застосунок), налаштування сервера — стандартні:
--   * власні пари: додатковий предикат semester_id = семестр тижня (застосунок його знає) —
--     індекс ex_slot_teacher (teacher_id, semester_id, …) дає ~20 слотів замість ~600;
--   * заміни: спершу заняття, які викладач замінює (частковий індекс ix_occurrence_substitute),
--     потім для КОЖНОГО з них — рядок розкладу через LATERAL (… OFFSET 0). OFFSET 0 — «бар'єр
--     оптимізації»: підзапит не зливається із зовнішнім, тож v_timetable виконується з умовою
--     slot_id = $1 за первинними ключами (Nested Loop), а не будується для всіх слотів.
--   Час планування лишається звичайним, бо кожна гілка — окрема невелика задача.
SELECT * FROM (
    SELECT l.*
    FROM timetable.v_lesson l
    WHERE l.teacher_id = (SELECT id FROM timetable.teacher WHERE full_name = :'q8_teacher')
      AND l.semester_id = (SELECT id FROM timetable.semester WHERE :'q8_from'::date BETWEEN starts_on AND ends_on)
      AND l.lesson_date BETWEEN :'q8_from' AND :'q8_to'
    UNION ALL
    SELECT o.id, o.lesson_date, o.status, timetable.fn_status_name(o.status), t.slot_id, t.semester_id,
           t.day_of_week, t.pair_no, t.starts_at, t.ends_at, t.week_kind, t.group_id, t.group_code,
           t.subgroup_no, t.discipline_id, t.discipline, t.discipline_short, t.lesson_type_code,
           t.lesson_type, t.teacher_id, t.teacher, o.substitute_teacher_id, st.short_name,
           t.classroom_id, t.classroom
    FROM timetable.lesson_occurrence o
    JOIN timetable.teacher st ON st.id = o.substitute_teacher_id
    CROSS JOIN LATERAL (SELECT * FROM timetable.v_timetable vt WHERE vt.slot_id = o.slot_id OFFSET 0) t
    WHERE o.substitute_teacher_id = (SELECT id FROM timetable.teacher WHERE full_name = :'q8_teacher')
      AND o.lesson_date BETWEEN :'q8_from' AND :'q8_to'
) x
ORDER BY lesson_date, pair_no
