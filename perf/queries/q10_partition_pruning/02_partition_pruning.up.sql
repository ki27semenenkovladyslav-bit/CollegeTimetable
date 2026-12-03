-- Секціонована копія журналу занять: RANGE за lesson_date, одна секція на навчальний рік
-- (від 1 вересня до 1 вересня наступного року — разом із літом, щоб межі були суцільними).
-- Робоча таблиця timetable.lesson_occurrence не змінюється: експеримент живе в схемі perf.
CREATE TABLE perf.lesson_occurrence_part (LIKE timetable.lesson_occurrence)
    PARTITION BY RANGE (lesson_date);

DO $$
DECLARE
    y record;
BEGIN
    FOR y IN
        SELECT start_year, starts_on,
               coalesce(lead(starts_on) OVER (ORDER BY start_year), ends_on + 1) AS next_start
        FROM timetable.academic_year
        ORDER BY start_year
    LOOP
        EXECUTE format('CREATE TABLE perf.lesson_occurrence_y%s PARTITION OF perf.lesson_occurrence_part '
                       'FOR VALUES FROM (%L) TO (%L)', y.start_year, y.starts_on, y.next_start);
    END LOOP;
END $$;

INSERT INTO perf.lesson_occurrence_part SELECT * FROM timetable.lesson_occurrence;
VACUUM (ANALYZE) perf.lesson_occurrence_part;
