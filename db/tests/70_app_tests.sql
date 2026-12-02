-- =====================================================================
-- Тести: об'єкти вебзастосунку (автентифікація, конфлікти, підбір аудиторій)
-- =====================================================================

SELECT test.check('Застосунок', 'fn_app_upsert_user створює користувача з bcrypt-хешем',
    (SELECT timetable.fn_app_upsert_user('test.admin', 'Тестовий адміністратор', 'admin', 'Secret-123') > 0));

SELECT test.check('Застосунок', 'Резервний адміністратор (правило «хоча б один активний адміністратор»)',
    (SELECT timetable.fn_app_upsert_user('test.root', 'Резервний адміністратор', 'admin', 'Secret-123') > 0));

SELECT test.check('Застосунок', 'Хеш пароля — bcrypt, а не відкритий текст',
    (SELECT password_hash LIKE '$2a$10$%' AND password_hash <> 'Secret-123' FROM app_user WHERE login = 'test.admin'));

SELECT test.check('Застосунок', 'fn_app_login: правильний пароль → користувач і роль (логін нечутливий до регістру)',
    (SELECT role = 'admin' AND login = 'test.admin' FROM fn_app_login(' Test.Admin ', 'Secret-123')));

SELECT test.check('Застосунок', 'fn_app_login: неправильний пароль → порожній результат',
    NOT EXISTS (SELECT 1 FROM fn_app_login('test.admin', 'wrong-password')));

CALL test.expect_ok('Застосунок', 'Деактивація користувача',
    $q$UPDATE app_user SET is_active = false WHERE login = 'test.admin'$q$);
SELECT test.check('Застосунок', 'fn_app_login: неактивний користувач не входить',
    NOT EXISTS (SELECT 1 FROM fn_app_login('test.admin', 'Secret-123')));

CALL test.expect_error('Застосунок', 'Пароль коротший за 8 символів відхиляється',
    $q$SELECT fn_app_upsert_user('test.short', 'Короткий пароль', 'viewer', '1234567')$q$,
    'TT060', 'rule_password_length');

CALL test.expect_error('Застосунок', 'Логін лише латиницею в нижньому регістрі (CHECK)',
    $q$INSERT INTO app_user (login, display_name, password_hash) VALUES ('Адмін', 'Х', '$2a$10$x')$q$,
    '23514', 'ck_app_user_login');

CALL test.expect_error('Застосунок', 'tt_readonly (MCP) не може прочитати хеші паролів',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_readonly;
           PERFORM password_hash FROM app_user;
       END $d$$q$,
    '42501');

CALL test.expect_error('Застосунок', 'Навіть tt_admin не читає колонку password_hash (колонкові права)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_admin;
           PERFORM password_hash FROM app_user;
       END $d$$q$,
    '42501');

CALL test.expect_ok('Застосунок', 'tt_admin бачить список користувачів без хешів',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_admin;
           PERFORM login, display_name, role FROM app_user;
           RESET ROLE;
       END $d$$q$);

CALL test.expect_ok('Застосунок', 'tt_viewer може автентифікуватися через fn_app_login (SECURITY DEFINER)',
    $q$DO $d$ BEGIN
           SET LOCAL ROLE tt_viewer;
           PERFORM * FROM fn_app_login('nobody', 'whatever-123');
           RESET ROLE;
       END $d$$q$);

-- Пояснення конфліктів розкладу
SELECT test.check('Застосунок', 'fn_slot_conflicts: слот підгрупи на місці пари всієї групи → «викладач» і «група»',
    (SELECT reasons @> ARRAY['викладач', 'група']
     FROM fn_slot_conflicts(test.id('W_DB_LAB1'), 1, 1, int4range(1, 3), test.id('R201'))
     WHERE slot_id = test.id('SL_DB_LEC')));

SELECT test.check('Застосунок', 'fn_slot_conflicts: зайнята аудиторія → «аудиторія»',
    (SELECT reasons = ARRAY['аудиторія']
     FROM fn_slot_conflicts(test.id('W_G3_MATH'), 1, 1, int4range(1, 3), test.id('R101'))
     WHERE slot_id = test.id('SL_DB_LEC')));

SELECT test.check('Застосунок', 'fn_slot_conflicts: вільна клітинка → немає конфліктів',
    NOT EXISTS (SELECT 1 FROM fn_slot_conflicts(test.id('W_G2_MATH'), 2, 5, int4range(1, 3), test.id('R101'))));

-- Підбір аудиторій і стан навантаження
SELECT test.check('Застосунок', 'fn_free_rooms_for: лекція для 24 студентів — кабінет на 32 місця підходить, на 20 і комп''ютерні класи — ні',
    (SELECT bool_or(classroom_id = test.id('R101'))
            AND NOT bool_or(classroom_id IN (test.id('R102'), test.id('R201'), test.id('R202')))
     FROM fn_free_rooms_for(test.id('W_G2_MATH'), 2, 5, int4range(1, 3))));

SELECT test.check('Застосунок', 'fn_free_rooms_for: зайнята аудиторія не пропонується',
    NOT EXISTS (SELECT 1 FROM fn_free_rooms_for(test.id('W_G2_MATH'), 1, 1, int4range(1, 3))
                WHERE classroom_id = test.id('R101')));

SELECT test.check('Застосунок', 'v_workload_status: лабораторну підгрупи 1 розставлено повністю (32 з 32 год)',
    (SELECT scheduled_hours = 32 AND remaining_hours = 0
     FROM v_workload_status WHERE workload_id = test.id('W_DB_LAB1')));
