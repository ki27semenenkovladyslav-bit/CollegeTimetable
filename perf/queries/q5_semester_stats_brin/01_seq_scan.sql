-- Q5. Тижнева статистика журналу за семестр: скільки занять проведено, замінено, скасовано.
--     Діапазон — один семестр (~4 % таблиці).
-- Варіант 1 — без індексу за датою: Seq Scan усієї таблиці (часто паралельний: Gather + воркери).
SELECT date_trunc('week', o.lesson_date)::date                AS week,
       count(*) FILTER (WHERE o.status = 'conducted')          AS conducted,
       count(*) FILTER (WHERE o.status = 'replaced')           AS replaced,
       count(*) FILTER (WHERE o.status = 'cancelled')          AS cancelled
FROM timetable.lesson_occurrence o
WHERE o.lesson_date >= :'s_from'
  AND o.lesson_date <  :'s_to'
GROUP BY 1
ORDER BY 1;
