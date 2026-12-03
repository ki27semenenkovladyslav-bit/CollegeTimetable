-- Q8. Кабінет викладача: заняття тижня — власні пари і заміни, які він проводить.
--     Тиждень 14–19.09.2026 містить одну заміну. Ідентифікатор викладача — InitPlan
--     (у застосунку — (SELECT fn_app_teacher_id())), як параметр, невідомий під час планування.
-- Варіант 1 — запит у тому вигляді, як його спершу написав застосунок (UNION ALL над v_lesson):
--   * v_lesson = 14 таблиць (журнал + v_timetable + v_group_year …) > from_collapse_limit = 8:
--     вкладене представлення планується ОКРЕМО, без знання про вибіркову умову зовнішнього рівня;
--   * гілка замін фільтрує lesson_occurrence (substitute_teacher_id), тож розклад v_timetable
--     будується для ВСІХ ~94 тис. слотів (Hash Join) — заради одного рядка;
--   * гілка власних пар обходить слоти викладача за всі 13 років (~600), хоча тиждень належить
--     одному семестру: зв'язку «дата → семестр» планувальник не знає.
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
