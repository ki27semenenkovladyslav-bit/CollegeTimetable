-- Q4. Сторінка журналу занять (50 записів), «гортання» від найновіших — сторінка № 2001.
-- Варіант 1 — OFFSET без індексу за датою:
--   * щоб пропустити 100 000 рядків, їх усе одно треба знайти й відсортувати:
--     Seq Scan + сортування всього журналу (або top-N heapsort на 100 050 рядків).
SELECT o.id, o.lesson_date, sl.pair_no, sl.group_id, o.status
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
ORDER BY o.lesson_date DESC, o.id DESC
OFFSET :page_offset
LIMIT :page_size;
