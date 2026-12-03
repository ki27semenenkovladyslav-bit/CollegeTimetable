-- Q8. Кабінет викладача: заняття тижня — власні пари і заміни, які він проводить.
-- Варіант 2 — той самий запит, але межі злиття підзапитів підняті (setup):
--     from_collapse_limit = join_collapse_limit = 16, geqo_threshold = 20.
--   * планувальник «бачить» усі 14 таблиць разом і веде з'єднання від вибіркових умов —
--     виконання падає до кількох мілісекунд;
--   * але повний перебір порядків з'єднання 14 таблиць коштує десятки мілісекунд ПЛАНУВАННЯ
--     на кожен виклик (Planning Time ≫ Execution Time) — для частого запиту кабінету це гірший
--     обмін, ніж повільне виконання; глобально так налаштовувати сервер не варто.
SELECT * FROM (
    SELECT l.*
    FROM timetable.v_lesson l
    WHERE l.teacher_id = (SELECT id FROM timetable.teacher WHERE full_name = :'q8_teacher')
      AND l.lesson_date BETWEEN :'q8_from' AND :'q8_to'
    UNION ALL
    SELECT l.*
    FROM timetable.v_lesson l
    WHERE l.substitute_teacher_id = (SELECT id FROM timetable.teacher WHERE full_name = :'q8_teacher')
      AND l.lesson_date BETWEEN :'q8_from' AND :'q8_to'
) x
ORDER BY lesson_date, pair_no
