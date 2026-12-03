-- Q11. Залежні колонки: «залишок запланованих занять по викладачах від дати» (66 тис. занять).
--      Статус «заплановано» буває лише в заняттях, що ще не відбулися, — статус і дата залежні.
-- Варіант 1 — без розширеної статистики (01.up.sql тимчасово її видаляє): планувальник множить
--   вибірковості статусу (~1 %) і дати (~5 %) як незалежні → оцінка ~1,2 тис. рядків замість 66 тис.;
--   для «малої» вибірки обрано Nested Loop — 66 тис. точкових звернень за індексом pk_schedule_slot.
SELECT t.short_name, count(*) AS planned_lessons
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
JOIN timetable.teacher t        ON t.id = sl.teacher_id
WHERE o.status = 'planned'
  AND o.lesson_date >= :'q11_from'
GROUP BY t.short_name
ORDER BY planned_lessons DESC, t.short_name
LIMIT 20;
