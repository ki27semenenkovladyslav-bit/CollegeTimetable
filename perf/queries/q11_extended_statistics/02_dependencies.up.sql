DROP STATISTICS IF EXISTS timetable.st_occurrence_status_date;
CREATE STATISTICS timetable.st_occurrence_status_date (dependencies) ON status, lesson_date FROM timetable.lesson_occurrence;
ANALYZE timetable.lesson_occurrence;
