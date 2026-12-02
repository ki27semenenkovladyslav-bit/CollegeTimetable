-- Демо-користувачі вебзастосунку. Пароль — змінна psql :web_password (TT_WEB_PASSWORD з .env).
-- Ідемпотентно: повторний запуск оновлює пароль і роль.
\o /dev/null
SELECT timetable.fn_app_upsert_user('admin',      'Адміністратор',                'admin',      :'web_password');
SELECT timetable.fn_app_upsert_user('dispatcher', 'Диспетчер навчальної частини', 'dispatcher', :'web_password');
SELECT timetable.fn_app_upsert_user('viewer',     'Перегляд розкладу',            'viewer',     :'web_password');
\o
