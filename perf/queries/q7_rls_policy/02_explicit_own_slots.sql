-- Q7. Варіант 2 — той самий UPDATE з явною умовою, ЕКВІВАЛЕНТНОЮ політиці:
--     slot_id IN (слоти поточного викладача). Для планувальника це вже умова з'єднання:
--     спершу ~20 слотів викладача за індексом ex_slot_teacher, далі заняття кожного слоту
--     за uq_occurrence (slot_id, lesson_date) — Nested Loop замість перегляду всіх занять періоду.
--     Політика RLS при цьому не зникає: вона перевіряє вже лише ~40 знайдених рядків.
--     Висновок: RLS — це гарантія безпеки, а не план доступу; запит застосунку має сам містити
--     вибіркову умову, а БД лише підтверджує, що чужого рядка він не торкнеться.
UPDATE timetable.lesson_occurrence
SET status = 'cancelled'
WHERE lesson_date BETWEEN :'q7_from' AND :'q7_to'
  AND slot_id IN (SELECT s.id
                  FROM timetable.schedule_slot s
                  WHERE s.teacher_id = (SELECT timetable.fn_app_teacher_id()))
