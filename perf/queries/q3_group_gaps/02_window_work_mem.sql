-- Q3. Варіант 2 — той самий запит, але для сесії збільшено work_mem
--     (02_window_work_mem.setup.psql): сортування відбувається в пам'яті
--     ("Sort Method: quicksort"), тимчасові файли зникають.
--     Глобально піднімати work_mem небезпечно: ліміт діє на КОЖЕН вузол сортування/хешування
--     кожного з'єднання, тому його збільшують точково (SET LOCAL / для ролі звітів).
WITH lessons AS (
    SELECT sl.group_id, o.lesson_date, sl.pair_no
    FROM timetable.lesson_occurrence o
    JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
    WHERE o.lesson_date >= :'q3_from'
      AND o.lesson_date <  :'q3_to'
      AND o.status <> 'cancelled'
      AND sl.subgroups @> 1
), ordered AS (
    SELECT group_id, lesson_date, pair_no,
           lag(pair_no) OVER (PARTITION BY group_id, lesson_date ORDER BY pair_no) AS prev_pair
    FROM lessons
)
SELECT count(*)                       AS gaps,
       count(DISTINCT group_id)       AS groups_with_gaps,
       sum(pair_no - prev_pair - 1)   AS missed_pairs
FROM ordered
WHERE pair_no - prev_pair > 1;
