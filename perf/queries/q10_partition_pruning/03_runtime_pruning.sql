-- Q10. Варіант 3 — та сама секціонована копія, але межі беруться з таблиці семестрів
--   (так пише застосунок: семестр за датою). Під час планування значення ще невідомі (InitPlan),
--   тому план містить УСІ 13 секцій, а відсікання відбувається ПІД ЧАС ВИКОНАННЯ, коли InitPlan
--   уже обчислено: невикористані секції в плані позначено (never executed).
--   Побічний ефект: план будувався для таблиці «на 1,44 млн рядків», тож планувальник обрав
--   паралельний Append (Gather Merge + 2 воркери) — для однієї секції варіант 2 цього не робить.
SELECT date_trunc('week', o.lesson_date)::date                AS week,
       count(*) FILTER (WHERE o.status = 'conducted')          AS conducted,
       count(*) FILTER (WHERE o.status = 'replaced')           AS replaced,
       count(*) FILTER (WHERE o.status = 'cancelled')          AS cancelled
FROM perf.lesson_occurrence_part o
WHERE o.lesson_date >= (SELECT s.starts_on FROM timetable.semester s WHERE :'s_from'::date BETWEEN s.starts_on AND s.ends_on)
  AND o.lesson_date <= (SELECT s.ends_on   FROM timetable.semester s WHERE :'s_from'::date BETWEEN s.starts_on AND s.ends_on)
GROUP BY 1
ORDER BY 1;
