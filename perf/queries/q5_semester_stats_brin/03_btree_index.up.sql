CREATE INDEX ix_perf_occurrence_date_btree ON timetable.lesson_occurrence (lesson_date);
ANALYZE timetable.lesson_occurrence;
