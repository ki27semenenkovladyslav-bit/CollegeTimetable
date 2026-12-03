-- Q10. Варіант 2 — секціонована копія (02_partition_pruning.up.sql): RANGE (lesson_date),
--   13 секцій — по одній на навчальний рік. Межі семестру — константи, тож відсікання секцій
--   (partition pruning) відбувається ПІД ЧАС ПЛАНУВАННЯ: у плані лишається одна секція
--   lesson_occurrence_y2025, решти 12 у плані немає взагалі. Seq Scan читає ~110 тис. рядків
--   одного року замість 1,44 млн — без жодного індексу.
SELECT date_trunc('week', o.lesson_date)::date                AS week,
       count(*) FILTER (WHERE o.status = 'conducted')          AS conducted,
       count(*) FILTER (WHERE o.status = 'replaced')           AS replaced,
       count(*) FILTER (WHERE o.status = 'cancelled')          AS cancelled
FROM perf.lesson_occurrence_part o
WHERE o.lesson_date >= :'s_from'
  AND o.lesson_date <  :'s_to'
GROUP BY 1
ORDER BY 1;
