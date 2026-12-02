-- Q5. Варіант 3 — звичайний B-tree за датою (03_btree_index.up.sql) для порівняння з BRIN:
--   точніший (без Recheck), але в рази більший за розміром і дорожчий в обслуговуванні
--   (кожна вставка в журнал оновлює B-tree; BRIN — лише підсумок діапазону сторінок).
SELECT date_trunc('week', o.lesson_date)::date                AS week,
       count(*) FILTER (WHERE o.status = 'conducted')          AS conducted,
       count(*) FILTER (WHERE o.status = 'replaced')           AS replaced,
       count(*) FILTER (WHERE o.status = 'cancelled')          AS cancelled
FROM timetable.lesson_occurrence o
WHERE o.lesson_date >= :'s_from'
  AND o.lesson_date <  :'s_to'
GROUP BY 1
ORDER BY 1;
