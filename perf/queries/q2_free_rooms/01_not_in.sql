-- Q2. Вільні аудиторії на задану дату й пару (диспетчеру треба терміново перенести заняття).
-- Варіант 1 — NOT IN з підзапитом, без індексу за датою:
--   * щоб знайти ~кількасот занять дня, PostgreSQL читає весь журнал (Seq Scan, 1,5 млн рядків);
--   * NOT IN виконується як hashed SubPlan; якби підзапит міг повернути NULL,
--     NOT IN повернув би ПОРОЖНІЙ результат (пастка трьохзначної логіки).
SELECT r.id, r.building, r.room_no, r.capacity
FROM timetable.classroom r
WHERE r.capacity >= :min_capacity
  AND r.id NOT IN (SELECT s.classroom_id
                   FROM timetable.lesson_occurrence o
                   JOIN timetable.schedule_slot s ON s.id = o.slot_id
                   WHERE o.lesson_date = :'day'
                     AND s.pair_no = :pair
                     AND o.status <> 'cancelled')
ORDER BY r.capacity, r.building, r.room_no;
