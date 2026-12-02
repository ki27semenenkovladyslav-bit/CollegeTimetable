-- Частковий індекс: скасовані заняття (~3 %) аудиторію не займають і в індекс не потрапляють
CREATE INDEX ix_perf_occurrence_active_date
    ON timetable.lesson_occurrence (lesson_date)
    INCLUDE (slot_id)
    WHERE status <> 'cancelled';
VACUUM (ANALYZE) timetable.lesson_occurrence;
