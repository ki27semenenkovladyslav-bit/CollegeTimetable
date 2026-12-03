-- Відновлення статистики st_occurrence_status_date, як у схемі (db/schema/40_schedule.sql).
-- Не варіант (назва не починається з номера): підключається через \ir з .up/.down варіантів.
DROP STATISTICS IF EXISTS timetable.st_occurrence_status_date;
SET ROLE tt_owner;
CREATE STATISTICS timetable.st_occurrence_status_date (mcv) ON status, lesson_date FROM timetable.lesson_occurrence;
ALTER STATISTICS timetable.st_occurrence_status_date SET STATISTICS 10000;
COMMENT ON STATISTICS timetable.st_occurrence_status_date IS 'Спільний розподіл (статус, дата) занять журналу';
ANALYZE timetable.lesson_occurrence;
RESET ROLE;
