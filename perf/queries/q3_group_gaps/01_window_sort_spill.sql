-- Q3. «Вікна» в розкладі груп за 6 навчальних років: пари, між якими в студента 1-ї підгрупи
--     є пропущена пара (для аналізу якості розкладу).
-- Варіант 1 — віконна функція lag() над з'єднанням журналу і слотів:
--   * усі заняття за 6 років треба відсортувати за (група, дата, пара);
--   * при стандартному work_mem = 4MB сортування не вміщується в пам'ять:
--     "Sort Method: external merge  Disk: …" і Temp Written Blocks у BUFFERS.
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
