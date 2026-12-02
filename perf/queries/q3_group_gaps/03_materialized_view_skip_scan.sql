-- Q3. Варіант 3 — матеріалізоване представлення «занять груп» з індексом
--     (group_id, lesson_date, pair_no) (03_materialized_view_skip_scan.up.sql):
--   * дані вже лежать у порядку PARTITION BY / ORDER BY віконної функції — вузла Sort немає;
--   * умова за датою стоїть НЕ на першій колонці індексу — PostgreSQL 18 виконує
--     skip scan («Index Searches: N» у EXPLAIN ANALYZE) замість читання всього індексу;
--   * ціна: представлення треба оновлювати (REFRESH MATERIALIZED VIEW CONCURRENTLY),
--     дані між оновленнями можуть бути неактуальними.
WITH ordered AS (
    SELECT group_id, lesson_date, pair_no,
           lag(pair_no) OVER (PARTITION BY group_id, lesson_date ORDER BY pair_no) AS prev_pair
    FROM perf.mv_group_lessons
    WHERE lesson_date >= :'q3_from'
      AND lesson_date <  :'q3_to'
      AND subgroups @> 1
)
SELECT count(*)                       AS gaps,
       count(DISTINCT group_id)       AS groups_with_gaps,
       sum(pair_no - prev_pair - 1)   AS missed_pairs
FROM ordered
WHERE pair_no - prev_pair > 1;
