-- Q10. Секціонування журналу занять: та сама тижнева статистика за семестр, що й у Q5
--      (~57 тис. занять із 1,44 млн, ~4 % таблиці), але замість індексу за датою — поділ таблиці.
-- Варіант 1 — звичайна (несекціонована) таблиця без індексу за датою: Seq Scan усіх 1,44 млн
--   рядків (паралельний: Gather + воркери), 96 % прочитаного відкидає фільтр.
SELECT date_trunc('week', o.lesson_date)::date                AS week,
       count(*) FILTER (WHERE o.status = 'conducted')          AS conducted,
       count(*) FILTER (WHERE o.status = 'replaced')           AS replaced,
       count(*) FILTER (WHERE o.status = 'cancelled')          AS cancelled
FROM timetable.lesson_occurrence o
WHERE o.lesson_date >= :'s_from'
  AND o.lesson_date <  :'s_to'
GROUP BY 1
ORDER BY 1;
