-- Q2. Варіант 3 — NOT EXISTS + частковий (partial) покривний індекс лише за
--     нескасованими заняттями (03_not_exists_partial_index.up.sql):
--     заняття дня знаходяться Index Only Scan за кількасот рядків замість 1,5 млн.
SELECT r.id, r.building, r.room_no, r.capacity
FROM timetable.classroom r
WHERE r.capacity >= :min_capacity
  AND NOT EXISTS (SELECT 1
                  FROM timetable.lesson_occurrence o
                  JOIN timetable.schedule_slot s ON s.id = o.slot_id
                  WHERE o.lesson_date = :'day'
                    AND s.pair_no = :pair
                    AND s.classroom_id = r.id
                    AND o.status <> 'cancelled')
ORDER BY r.capacity, r.building, r.room_no;
