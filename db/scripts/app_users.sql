-- Демо-користувачі вебзастосунку — по одному на кожну з п'яти ролей.
-- Пароль — змінна psql :web_password (TT_WEB_PASSWORD з .env). Виконується ПІСЛЯ генерації даних:
-- викладач і студент прив'язуються до реальних записів. Ідемпотентно: повторний запуск
-- оновлює роль, прив'язку й пароль і знову активує запис.
\o /dev/null
SELECT timetable.fn_app_upsert_user('admin',      'Адміністратор',                'admin',      :'web_password');
SELECT timetable.fn_app_upsert_user('dispatcher', 'Диспетчер навчальної частини', 'dispatcher', :'web_password');
SELECT timetable.fn_app_upsert_user('viewer',     'Перегляд розкладу',            'viewer',     :'web_password');

-- Студент групи 4КІ1 і викладач із реальним навантаженням у цій групі: з найбільшим
-- річним навантаженням серед тих, хто веде заняття 4КІ1 у поточному семестрі.
-- Без даних (scale = none, тестова БД) рядків немає — записи не створюються.
WITH grp AS (
    SELECT gy.group_id, gy.group_code, gy.academic_year_id
    FROM timetable.v_group_year gy
    JOIN timetable.academic_year y ON y.id = gy.academic_year_id
    WHERE gy.group_code = '4КІ1'
    ORDER BY (current_date BETWEEN y.starts_on AND y.ends_on) DESC, y.start_year DESC
    LIMIT 1
), sem AS (
    SELECT s.id
    FROM timetable.semester s, grp
    WHERE s.academic_year_id = grp.academic_year_id
    ORDER BY (current_date BETWEEN s.starts_on AND s.ends_on) DESC, s.starts_on
    LIMIT 1
), candidate AS (
    SELECT t.id, t.full_name::text AS full_name,
           (SELECT sum(w2.hours)
            FROM timetable.workload_assignment w2
            JOIN timetable.semester s2 ON s2.id = w2.semester_id
            WHERE w2.teacher_id = t.id AND s2.academic_year_id = grp.academic_year_id) AS year_hours
    FROM grp
    JOIN timetable.schedule_slot sl ON sl.group_id = grp.group_id AND sl.semester_id = (SELECT id FROM sem)
    JOIN timetable.teacher t        ON t.id = sl.teacher_id
    WHERE t.dismissed_on IS NULL
    GROUP BY t.id, t.full_name, grp.academic_year_id
    ORDER BY year_hours DESC, t.id
    LIMIT 1
)
SELECT timetable.fn_app_upsert_user('teacher', candidate.full_name, 'teacher', :'web_password', candidate.id, NULL)
FROM candidate;

-- Студент — справжній запис контингенту 4КІ1 (перший за списком); без контингенту — лише група
WITH grp AS (
    SELECT gy.group_id, gy.group_code
    FROM timetable.v_group_year gy
    JOIN timetable.academic_year y ON y.id = gy.academic_year_id
    WHERE gy.group_code = '4КІ1'
    ORDER BY (current_date BETWEEN y.starts_on AND y.ends_on) DESC, y.start_year DESC
    LIMIT 1
)
SELECT timetable.fn_app_upsert_user('student',
           coalesce(s.last_name || ' ' || s.first_name, 'Студент') || ', студент ' || grp.group_code, 'student',
           :'web_password', NULL, grp.group_id, s.id)
FROM grp
LEFT JOIN LATERAL (
    SELECT st.id, st.last_name, st.first_name
    FROM timetable.student st
    WHERE st.group_id = grp.group_id
    ORDER BY st.last_name, st.first_name, st.id
    LIMIT 1
) s ON true;
\o

SELECT u.login AS "Логін", u.role AS "Роль", u.display_name AS "Ім'я"
FROM timetable.app_user u
WHERE u.login IN ('admin', 'dispatcher', 'teacher', 'student', 'viewer')
ORDER BY u.role DESC;
