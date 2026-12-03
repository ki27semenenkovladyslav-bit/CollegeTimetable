-- Q7. Row-level security у плані виконання: викладачка (роль tt_teacher) скасовує всі свої
--     заняття за два тижні. Умову «лише мої» запит НЕ містить — її додає політика RLS
--     p_occurrence_teacher_own (80_security.sql).
-- Варіант 1 — покладаємося лише на RLS:
--   * політика стає ФІЛЬТРОМ (Filter: … hashed SubPlan), а не шляхом доступу — індекс обирається
--     лише за датою (друга колонка uq_occurrence → skip scan PostgreSQL 18), і всі ~7 тис. занять
--     періоду перевіряються політикою, щоб залишити ~40 власних (Rows Removed by Filter);
--   * EXISTS із політики планувальник сам перетворив на хешований SubPlan: множину слотів
--     викладача (InitPlan із fn_app_teacher_id()) обчислено один раз, а не для кожного рядка;
--   * WITH CHECK політики (SubPlan у вузлі Update) перевіряє кожен змінений рядок.
UPDATE timetable.lesson_occurrence
SET status = 'cancelled'
WHERE lesson_date BETWEEN :'q7_from' AND :'q7_to'
