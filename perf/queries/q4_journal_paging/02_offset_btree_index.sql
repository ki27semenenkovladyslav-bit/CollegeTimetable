-- Q4. Варіант 2 — OFFSET + B-tree індекс (lesson_date, id) у порядку сортування:
--   * сортування зникає (Index Scan Backward), але OFFSET усе одно ЧИТАЄ і відкидає
--     100 000 рядків (і для кожного виконує з'єднання): що далі сторінка — то повільніше.
SELECT o.id, o.lesson_date, sl.pair_no, sl.group_id, o.status
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
ORDER BY o.lesson_date DESC, o.id DESC
OFFSET :page_offset
LIMIT :page_size;
