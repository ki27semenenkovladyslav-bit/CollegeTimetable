-- Покривний B-tree індекс: ключ — дата заняття, решта потрібних колонок — у INCLUDE
CREATE INDEX ix_perf_occurrence_date_cover
    ON timetable.lesson_occurrence (lesson_date)
    INCLUDE (slot_id, status, substitute_teacher_id);
-- Index Only Scan потребує актуальної карти видимості
VACUUM (ANALYZE) timetable.lesson_occurrence;
