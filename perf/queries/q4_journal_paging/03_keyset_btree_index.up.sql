CREATE INDEX ix_perf_occurrence_date_id ON timetable.lesson_occurrence (lesson_date, id);
ANALYZE timetable.lesson_occurrence;
