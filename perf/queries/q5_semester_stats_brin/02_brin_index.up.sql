CREATE INDEX ix_perf_occurrence_date_brin ON timetable.lesson_occurrence USING brin (lesson_date);
ANALYZE timetable.lesson_occurrence;
