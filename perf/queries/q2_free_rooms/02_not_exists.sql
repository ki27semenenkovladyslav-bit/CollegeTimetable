-- Q2. Варіант 2 — NOT EXISTS: планувальник перетворює його на Anti Join
--     (коректна семантика з NULL, можливість обрати Hash/Nested Loop Anti Join).
--     Без індексу за датою журнал усе одно читається повністю — переписування
--     саме по собі не прибирає головну вартість.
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
