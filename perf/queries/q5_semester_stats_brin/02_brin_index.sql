-- Q5. Варіант 2 — BRIN-індекс за датою (02_brin_index.up.sql).
--   Журнал заповнюється в хронологічному порядку, тож фізичне розташування рядків
--   корелює з lesson_date (pg_stats.correlation ≈ 1). BRIN зберігає лише min/max дати
--   для кожних 128 сторінок: індекс у сотні разів менший за B-tree, а Bitmap Heap Scan
--   читає тільки потрібні діапазони сторінок (з невеликою кількістю «зайвих» рядків —
--   Rows Removed by Index Recheck).
SELECT date_trunc('week', o.lesson_date)::date                AS week,
       count(*) FILTER (WHERE o.status = 'conducted')          AS conducted,
       count(*) FILTER (WHERE o.status = 'replaced')           AS replaced,
       count(*) FILTER (WHERE o.status = 'cancelled')          AS cancelled
FROM timetable.lesson_occurrence o
WHERE o.lesson_date >= :'s_from'
  AND o.lesson_date <  :'s_to'
GROUP BY 1
ORDER BY 1;
