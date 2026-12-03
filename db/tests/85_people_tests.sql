-- =====================================================================
-- Тести: особи — контакти викладачів, контингент студентів, фото, прив'язка облікового запису
-- студента до особи, права на персональні дані, RLS контингенту, самообслуговування.
-- Виконується після 80_roles_tests.sql (користувачі test.teacher → T1, test.student → G1).
-- =====================================================================

-- Контингент: G1 (з підгрупами) — 4 студенти, G2 — 2, G3 (без підгруп) — 1; GP — окрема група для
-- перевірки ON DELETE SET NULL (subgroup_no)
DO $fx$
DECLARE
    v_id integer;
    v_spec smallint := (SELECT specialty_id FROM study_group WHERE id = test.id('G1'));
BEGIN
    INSERT INTO student (group_id, subgroup_no, last_name, first_name, patronymic, record_book_no, birth_date, email)
    VALUES (test.id('G1'), 1, 'Андрієнко', 'Олена', 'Петрівна', '20-00001', '2005-03-14', 'andriienko.o@stud.test.example')
    RETURNING id INTO v_id;
    PERFORM test.put('ST1', v_id);
    INSERT INTO student (group_id, subgroup_no, last_name, first_name, record_book_no, birth_date)
    VALUES (test.id('G1'), 1, 'Бойко', 'Іван', '20-00002', '2005-07-01') RETURNING id INTO v_id;
    PERFORM test.put('ST2', v_id);
    INSERT INTO student (group_id, subgroup_no, last_name, first_name, record_book_no, birth_date, phone)
    VALUES (test.id('G1'), 2, 'Вовк', 'Марія', '20-00003', '2005-11-20', '+380501112233') RETURNING id INTO v_id;
    PERFORM test.put('ST3', v_id);
    INSERT INTO student (group_id, subgroup_no, last_name, first_name, record_book_no, birth_date)
    VALUES (test.id('G1'), 2, 'Гнатюк', 'Тарас', '20-00004', '2004-12-31') RETURNING id INTO v_id;
    PERFORM test.put('ST4', v_id);
    INSERT INTO student (group_id, subgroup_no, last_name, first_name, record_book_no, birth_date)
    VALUES (test.id('G2'), 1, 'Дорошенко', 'Анна', '20-00005', '2005-02-02') RETURNING id INTO v_id;
    PERFORM test.put('ST5', v_id);
    INSERT INTO student (group_id, last_name, first_name, record_book_no, birth_date)
    VALUES (test.id('G2'), 'Жук', 'Петро', '20-00006', '2005-04-04') RETURNING id INTO v_id;
    PERFORM test.put('ST6', v_id);
    INSERT INTO student (group_id, last_name, first_name, record_book_no, birth_date)
    VALUES (test.id('G3'), 'Заєць', 'Ольга', '20-00007', '2005-05-05') RETURNING id INTO v_id;
    PERFORM test.put('ST7', v_id);

    INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
    VALUES (v_spec, 2020, 8, 2) RETURNING id INTO v_id;
    PERFORM test.put('GP', v_id);
    INSERT INTO subgroup VALUES (v_id, 1, 1), (v_id, 2, 1);
    INSERT INTO student (group_id, subgroup_no, last_name, first_name, record_book_no, birth_date)
    VALUES (v_id, 1, 'Іваненко', 'Ігор', '20-00008', '2005-06-06'), (v_id, 2, 'Кулик', 'Ірина', '20-00009', '2005-07-07');
END $fx$;

-- ---------------------------------------------------------------- домени й обмеження
CALL test.expect_error('Особи', 'E-mail студента — лише у правильному форматі (домен email_address)',
    $q$UPDATE student SET email = 'Not An Email' WHERE id = test.id('ST2')$q$, '23514', 'ck_email_address');
CALL test.expect_error('Особи', 'Телефон викладача — лише +380XXXXXXXXX (домен phone_ua)',
    $q$UPDATE teacher SET phone = '067 123 45 67' WHERE id = test.id('T2')$q$, '23514', 'ck_phone_ua');
CALL test.expect_ok('Особи', 'Правильні контакти й кабінет викладача зберігаються',
    $q$UPDATE teacher SET email = 't2@college.test.example', phone = '+380671234567', office_id = test.id('R301')
       WHERE id = test.id('T2')$q$);
CALL test.expect_error('Особи', 'Службова пошта викладача унікальна',
    $q$UPDATE teacher SET email = 't2@college.test.example' WHERE id = test.id('T3')$q$, '23505', 'uq_teacher_email');
CALL test.expect_error('Особи', 'Номер залікової книжки унікальний',
    $q$INSERT INTO student (group_id, last_name, first_name, record_book_no, birth_date)
       VALUES (test.id('G3'), 'Лисенко', 'Олег', '20-00001', '2005-01-01')$q$, '23505', 'uq_student_record_book');
CALL test.expect_error('Особи', 'Залікова книжка — у форматі РР-ННННН',
    $q$INSERT INTO student (group_id, last_name, first_name, record_book_no, birth_date)
       VALUES (test.id('G3'), 'Лисенко', 'Олег', '2020-1', '2005-01-01')$q$, '23514', 'ck_student_record_book');
CALL test.expect_error('Особи', 'Підгрупа студента — лише наявна підгрупа ЙОГО групи (складений FK)',
    $q$UPDATE student SET subgroup_no = 1 WHERE id = test.id('ST7')$q$, '23503', 'fk_student_subgroup');
CALL test.expect_ok('Особи', 'Скасування поділу на підгрупи (обидві підгрупи) не видаляє студентів',
    $q$DELETE FROM subgroup WHERE group_id = test.id('GP')$q$, true);
SELECT test.check('Особи', 'ON DELETE SET NULL (subgroup_no): номер підгрупи обнулено, група лишилась',
    (SELECT count(*) = 2 AND bool_and(subgroup_no IS NULL AND group_id = test.id('GP'))
     FROM student WHERE group_id = test.id('GP')));

-- ---------------------------------------------------------------- фото
CALL test.expect_error('Особи', 'Фото: вміст має відповідати типу (сигнатура PNG)',
    $q$INSERT INTO teacher_photo (teacher_id, content_type, content)
       VALUES (test.id('T2'), 'image/png', decode(repeat('41', 200), 'hex'))$q$, '23514', 'ck_teacher_photo_type');
CALL test.expect_error('Особи', 'Фото: не більше 512 КБ',
    $q$INSERT INTO teacher_photo (teacher_id, content_type, content)
       VALUES (test.id('T2'), 'image/jpeg', '\xffd8ff'::bytea || decode(repeat('00', 600000), 'hex'))$q$,
    '23514', 'ck_teacher_photo_size');
CALL test.expect_error('Особи', 'Фото: лише JPEG, PNG або WebP',
    $q$INSERT INTO student_photo (student_id, content_type, content)
       VALUES (test.id('ST2'), 'image/gif', '\x474946383961'::bytea || decode(repeat('00', 200), 'hex'))$q$,
    '23514', 'ck_student_photo_type');
CALL test.expect_ok('Особи', 'Фото: правильний JPEG зберігається',
    $q$INSERT INTO student_photo (student_id, content_type, content)
       VALUES (test.id('ST2'), 'image/jpeg', '\xffd8ffe0'::bytea || decode(repeat('00', 300), 'hex')),
              (test.id('ST5'), 'image/jpeg', '\xffd8ffe0'::bytea || decode(repeat('00', 300), 'hex'))$q$);

-- ---------------------------------------------------------------- обліковий запис студента
CALL test.expect_error('Особи', 'Обліковий запис студента — лише зі студентом своєї групи (складений FK)',
    $q$UPDATE app_user SET student_id = test.id('ST5') WHERE login = 'test.student'$q$, '23503', 'fk_app_user_student');
CALL test.expect_error('Особи', 'Викладачу прив''язка до студента заборонена (ck_app_user_binding)',
    $q$UPDATE app_user SET student_id = test.id('ST1'), group_id = test.id('G1') WHERE login = 'test.teacher'$q$,
    '23514', 'ck_app_user_binding');
CALL test.expect_ok('Особи', 'Студента G1 прив''язано до облікового запису test.student',
    $q$UPDATE app_user SET student_id = test.id('ST1') WHERE login = 'test.student'$q$);
CALL test.expect_ok('Особи', 'Переведення студента в іншу групу',
    $q$UPDATE student SET group_id = test.id('G2') WHERE id = test.id('ST1')$q$);
SELECT test.check('Особи', 'ON UPDATE CASCADE: обліковий запис перейшов у нову групу студента',
    (SELECT group_id = test.id('G2') FROM app_user WHERE login = 'test.student'));
CALL test.expect_ok('Особи', 'Повернення студента в групу G1',
    $q$UPDATE student SET group_id = test.id('G1') WHERE id = test.id('ST1')$q$);

-- ---------------------------------------------------------------- права й RLS
CALL test.expect_error('Особи', 'Публічний перегляд (tt_viewer) не бачить контактів викладачів',
    $q$DO $d$ BEGIN SET LOCAL ROLE tt_viewer; PERFORM email FROM teacher; END $d$$q$, '42501');
CALL test.expect_error('Особи', 'Публічний перегляд (tt_viewer) не бачить контингенту',
    $q$DO $d$ BEGIN SET LOCAL ROLE tt_viewer; PERFORM full_name FROM student; END $d$$q$, '42501');
SELECT test.check('Особи', 'Студент бачить службову пошту й кабінет викладача',
    test.as_role('tt_student', 'test.student',
        $q$SELECT count(email) >= 1 AND count(office_id) >= 1 FROM teacher WHERE id = test.id('T2')$q$));
CALL test.expect_error('Особи', 'Студент не бачить телефонів викладачів',
    $q$DO $d$ BEGIN SET LOCAL ROLE tt_student; PERFORM phone FROM teacher; END $d$$q$, '42501');
CALL test.expect_error('Особи', 'Студент не бачить залікових книжок і контактів одногрупників',
    $q$DO $d$ BEGIN SET LOCAL ROLE tt_student; PERFORM record_book_no, phone FROM student; END $d$$q$, '42501');
SELECT test.check('Особи', 'RLS: студент бачить лише свою групу (4 студенти G1)',
    test.as_role('tt_student', 'test.student',
        $q$SELECT count(*) = 4 AND bool_and(group_id = test.id('G1')) FROM student$q$));
SELECT test.check('Особи', 'RLS: студент бачить фото лише одногрупників',
    test.as_role('tt_student', 'test.student',
        $q$SELECT array_agg(student_id) = ARRAY[test.id('ST2')] FROM student_photo$q$));
SELECT test.check('Особи', 'Власний профіль студента (v_my_student): залікова книжка й пошта',
    test.as_role('tt_student', 'test.student',
        $q$SELECT record_book_no = '20-00001' AND email IS NOT NULL FROM v_my_student$q$));
SELECT test.check('Особи', 'RLS: викладач бачить студентів лише тих груп, де веде заняття',
    test.as_role('tt_teacher', 'test.teacher',
        format($q$SELECT count(*) = %s FROM student$q$,
               (SELECT count(*) FROM student
                WHERE group_id IN (SELECT group_id FROM schedule_slot WHERE teacher_id = test.id('T1'))))));
SELECT test.check('Особи', 'Навчальна частина бачить увесь контингент',
    test.as_role('tt_dispatcher', 'dispatcher@test',
        format($q$SELECT count(*) = %s FROM student$q$, (SELECT count(*) FROM student))));

-- ---------------------------------------------------------------- самообслуговування
-- Виклик і перевірка стану — окремими командами: підзапити однієї команди бачать знімок на її початок
SELECT test.check('Особи', 'Викладач змінює власні контакти (fn_app_set_my_contacts)',
    test.as_role('tt_teacher', 'test.teacher',
        $q$SELECT true FROM fn_app_set_my_contacts('T1.Own@College.Test.Example', '+380 (67) 765-43-21')$q$));
SELECT test.check('Особи', 'Пошту зведено до нижнього регістру, номер — до +380XXXXXXXXX; чужі контакти не змінено',
    (SELECT email = 't1.own@college.test.example' AND phone = '+380677654321' FROM teacher WHERE id = test.id('T1'))
    AND (SELECT email = 't2@college.test.example' FROM teacher WHERE id = test.id('T2')));
CALL test.expect_error('Особи', 'Самообслуговування: неправильна пошта відхиляється доменом',
    $q$DO $d$ BEGIN
           PERFORM set_config('timetable.app_user', 'test.teacher', true);
           SET LOCAL ROLE tt_teacher;
           PERFORM fn_app_set_my_contacts('без собачки', NULL);
       END $d$$q$, '23514', 'ck_email_address');
CALL test.expect_error('Особи', 'Без прив''язки до особи власних контактів немає (TT070)',
    $q$DO $d$ BEGIN
           PERFORM set_config('timetable.app_user', 'dispatcher@test', true);
           SET LOCAL ROLE tt_dispatcher;
           PERFORM fn_app_set_my_contacts('x@test.example', NULL);
       END $d$$q$, 'TT070', 'rule_profile_owner');
SELECT test.check('Особи', 'Студент завантажує власне фото (fn_app_set_my_photo)',
    test.as_role('tt_student', 'test.student',
        $q$SELECT true FROM fn_app_set_my_photo('\x89504e470d0a1a0a'::bytea || decode(repeat('00', 300), 'hex'), 'image/png')$q$));
SELECT test.check('Особи', 'Фото збережено саме для студента облікового запису',
    EXISTS (SELECT 1 FROM student_photo WHERE student_id = test.id('ST1') AND content_type = 'image/png'));
SELECT test.check('Особи', 'Студент видаляє власне фото',
    test.as_role('tt_student', 'test.student', $q$SELECT true FROM fn_app_delete_my_photo()$q$));
SELECT test.check('Особи', 'Видалено лише власне фото, фото одногрупника лишилось',
    NOT EXISTS (SELECT 1 FROM student_photo WHERE student_id = test.id('ST1'))
    AND EXISTS (SELECT 1 FROM student_photo WHERE student_id = test.id('ST2')));
