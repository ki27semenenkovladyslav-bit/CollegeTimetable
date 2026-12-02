-- Q4. Варіант 3 — keyset-пагінація («seek method») з тим самим індексом:
--   * замість «пропусти N рядків» — «рядки, менші за останній показаний ключ»;
--   * порівняння кортежів (lesson_date, id) < (…, …) — sargable-умова для складеного індексу:
--     читаються рівно 50 записів незалежно від номера сторінки.
--   * :k_date / :k_id — ключ останнього рядка попередньої сторінки (обчислює perf/run.sh).
SELECT o.id, o.lesson_date, sl.pair_no, sl.group_id, o.status
FROM timetable.lesson_occurrence o
JOIN timetable.schedule_slot sl ON sl.id = o.slot_id
WHERE (o.lesson_date, o.id) < (:'k_date'::date, :k_id)
ORDER BY o.lesson_date DESC, o.id DESC
LIMIT :page_size;
