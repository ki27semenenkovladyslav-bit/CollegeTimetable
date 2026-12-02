-- =====================================================================
-- Фікстура тестів (поверх довідників db/seed/10_reference.sql).
--   2020/2021 — минулий рік: перевірки розкладу та журналу занять
--   2030/2031 — рік, у якому група вже не навчається (TT012)
--   2090/2091 — майбутній рік: зворотні перевірки та "заняття в майбутньому"
-- =====================================================================
DO $fx$
DECLARE
    v_c_it    smallint := (SELECT id FROM cycle_commission WHERE name = 'Комп''ютерної інженерії та програмування');
    v_c_math  smallint := (SELECT id FROM cycle_commission WHERE name = 'Природничо-математичних дисциплін');
    v_pos     smallint := (SELECT id FROM staff_position WHERE name = 'Викладач');
    v_spec    smallint := (SELECT id FROM specialty WHERE code = '123');
    v_id      integer;
    v_start   date;
BEGIN
    -- Довідкові ключі
    PERFORM test.put('C_IT', v_c_it);
    PERFORM test.put('C_MATH', v_c_math);
    PERFORM test.put('LT_LEC',  (SELECT id FROM lesson_type WHERE code = 'LEC'));
    PERFORM test.put('LT_PRAC', (SELECT id FROM lesson_type WHERE code = 'PRAC'));
    PERFORM test.put('LT_LAB',  (SELECT id FROM lesson_type WHERE code = 'LAB'));
    PERFORM test.put('LT_EXAM', (SELECT id FROM lesson_type WHERE code = 'EXAM'));
    PERFORM test.put('D_DB',    (SELECT id FROM discipline WHERE name = 'Бази даних'));
    PERFORM test.put('D_MATH',  (SELECT id FROM discipline WHERE name = 'Математика'));
    PERFORM test.put('D_PHYS',  (SELECT id FROM discipline WHERE name = 'Фізика'));
    PERFORM test.put('D_AUDIT', (SELECT id FROM discipline WHERE name = 'Аудит'));
    PERFORM test.put('D_FIN',   (SELECT id FROM discipline WHERE name = 'Фінанси'));
    PERFORM test.put('D_STAT',  (SELECT id FROM discipline WHERE name = 'Статистика'));

    -- Викладачі
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on)
    VALUES ('Тестенко', 'Іван', 'Петрович', v_c_it, v_pos, 1.00, '2010-08-25') RETURNING id INTO v_id;
    PERFORM test.put('T1', v_id);
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on)
    VALUES ('Перевіренко', 'Олена', 'Іванівна', v_c_it, v_pos, 1.00, '2010-08-25') RETURNING id INTO v_id;
    PERFORM test.put('T2', v_id);
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on)
    VALUES ('Контроленко', 'Андрій', 'Сергійович', v_c_it, v_pos, 1.00, '2010-08-25') RETURNING id INTO v_id;
    PERFORM test.put('T3', v_id);
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on)
    VALUES ('Навантаженко', 'Ірина', 'Олегівна', v_c_it, v_pos, 0.50, '2010-08-25') RETURNING id INTO v_id;
    PERFORM test.put('T4', v_id);
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on)
    VALUES ('Математиченко', 'Петро', 'Васильович', v_c_math, v_pos, 1.00, '2010-08-25') RETURNING id INTO v_id;
    PERFORM test.put('T5', v_id);
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on, dismissed_on)
    VALUES ('Звільненко', 'Олег', 'Ігорович', v_c_it, v_pos, 1.00, '2005-08-25', '2015-06-30') RETURNING id INTO v_id;
    PERFORM test.put('T6', v_id);
    INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id, rate, hired_on, dismissed_on)
    VALUES ('Тимчасенко', 'Юрій', 'Петрович', v_c_it, v_pos, 1.00, '2010-08-25', '2020-12-01') RETURNING id INTO v_id;
    PERFORM test.put('T7', v_id);

    -- Групи (специальність 123 КІ): G1 30 студ. (15/15), G2 24 (12/12), G3 20 (без підгруп), G9 — набір 2090
    INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
    VALUES (v_spec, 2020, 1, 30) RETURNING id INTO v_id;
    PERFORM test.put('G1', v_id);
    INSERT INTO subgroup VALUES (v_id, 1, 15), (v_id, 2, 15);
    INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
    VALUES (v_spec, 2020, 2, 24) RETURNING id INTO v_id;
    PERFORM test.put('G2', v_id);
    INSERT INTO subgroup VALUES (v_id, 1, 12), (v_id, 2, 12);
    INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
    VALUES (v_spec, 2020, 3, 20) RETURNING id INTO v_id;
    PERFORM test.put('G3', v_id);
    INSERT INTO study_group (specialty_id, admission_year, group_no, students_count)
    VALUES (v_spec, 2090, 1, 30) RETURNING id INTO v_id;
    PERFORM test.put('G9', v_id);

    -- Аудиторії
    INSERT INTO classroom (building, room_no, room_type_id, capacity)
    VALUES (1, '101', (SELECT id FROM room_type WHERE code = 'CLASS'), 32) RETURNING id INTO v_id;
    PERFORM test.put('R101', v_id);
    INSERT INTO classroom (building, room_no, room_type_id, capacity)
    VALUES (1, '102', (SELECT id FROM room_type WHERE code = 'CLASS'), 20) RETURNING id INTO v_id;
    PERFORM test.put('R102', v_id);
    INSERT INTO classroom (building, room_no, room_type_id, capacity)
    VALUES (2, '201', (SELECT id FROM room_type WHERE code = 'COMPUTER'), 16) RETURNING id INTO v_id;
    PERFORM test.put('R201', v_id);
    INSERT INTO classroom (building, room_no, room_type_id, capacity)
    VALUES (2, '202', (SELECT id FROM room_type WHERE code = 'COMPUTER'), 30) RETURNING id INTO v_id;
    PERFORM test.put('R202', v_id);
    INSERT INTO classroom (building, room_no, room_type_id, capacity)
    VALUES (1, '301', (SELECT id FROM room_type WHERE code = 'LECTURE'), 90) RETURNING id INTO v_id;
    PERFORM test.put('R301', v_id);

    -- Календар: 2020/2021 (семестр 1: 16 навчальних тижнів + 1 тиждень сесії)
    INSERT INTO academic_year (start_year, starts_on, ends_on)
    VALUES (2020, '2020-09-01', '2021-06-30') RETURNING id INTO v_id;
    PERFORM test.put('Y2020', v_id);
    v_start := date_trunc('week', DATE '2020-09-01' + 6)::date;          -- перший понеділок >= 1 вересня
    INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
    VALUES (v_id, 1, v_start, v_start + 17 * 7 - 1) RETURNING id INTO v_id;
    PERFORM test.put('S1', v_id);
    PERFORM fn_generate_study_weeks(v_id, 16);

    INSERT INTO academic_year (start_year, starts_on, ends_on)
    VALUES (2030, '2030-09-01', '2031-06-30') RETURNING id INTO v_id;
    PERFORM test.put('Y2030', v_id);
    v_start := date_trunc('week', DATE '2030-09-01' + 6)::date;
    INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
    VALUES (v_id, 1, v_start, v_start + 17 * 7 - 1) RETURNING id INTO v_id;
    PERFORM test.put('S2030', v_id);
    PERFORM fn_generate_study_weeks(v_id, 16);

    INSERT INTO academic_year (start_year, starts_on, ends_on)
    VALUES (2090, '2090-09-01', '2091-06-30') RETURNING id INTO v_id;
    PERFORM test.put('Y2090', v_id);
    v_start := date_trunc('week', DATE '2090-09-01' + 6)::date;
    INSERT INTO semester (academic_year_id, term, starts_on, ends_on)
    VALUES (v_id, 1, v_start, v_start + 17 * 7 - 1) RETURNING id INTO v_id;
    PERFORM test.put('S9', v_id);
    PERFORM fn_generate_study_weeks(v_id, 16);
END $fx$;

-- Навчальний план (окремий блок: підгрупи вже зафіксовані COMMIT-ом, відкладені перевірки пройдено)
DO $fx$
DECLARE
    v_id integer;
BEGIN
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G1'), test.id('D_DB'), test.id('LT_LEC'), 32, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_DB_LEC', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G1'), test.id('D_DB'), test.id('LT_LAB'), 32, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_DB_LAB', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G1'), test.id('D_MATH'), test.id('LT_LEC'), 64, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_MATH_LEC', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G1'), test.id('D_MATH'), test.id('LT_PRAC'), 32, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_MATH_PRAC', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G1'), test.id('D_DB'), test.id('LT_EXAM'), 10, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_DB_EXAM', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G2'), test.id('D_MATH'), test.id('LT_LEC'), 32, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_G2_MATH', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G2'), test.id('D_DB'), test.id('LT_LEC'), 32, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_T7', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G3'), test.id('D_DB'), test.id('LT_LAB'), 32, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_G3_LAB', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G3'), test.id('D_MATH'), test.id('LT_LEC'), 192, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_G3_MATH', v_id);
    -- Великі позааудиторні обсяги для перевірки граничного навантаження
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G2'), test.id('D_AUDIT'), test.id('LT_EXAM'), 400, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_BIG1', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G2'), test.id('D_FIN'), test.id('LT_EXAM'), 400, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_BIG2', v_id);
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S1'), test.id('G2'), test.id('D_STAT'), test.id('LT_EXAM'), 400, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_BIG3', v_id);
    -- Майбутній семестр
    INSERT INTO curriculum_item (semester_id, group_id, discipline_id, lesson_type_id, hours, by_subgroups)
    VALUES (test.id('S9'), test.id('G9'), test.id('D_MATH'), test.id('LT_LEC'), 32, NULL) RETURNING id INTO v_id;
    PERFORM test.put('CI_G9', v_id);

    -- Педагогічне навантаження (semester_id і group_id заповнює тригер)
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_DB_LEC'), test.id('T1'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_DB_LEC', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, subgroup_no, teacher_id, hours)
    VALUES (test.id('CI_DB_LAB'), 1, test.id('T1'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_DB_LAB1', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, subgroup_no, teacher_id, hours)
    VALUES (test.id('CI_DB_LAB'), 2, test.id('T2'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_DB_LAB2', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_MATH_LEC'), test.id('T5'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_MATH_LEC', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_MATH_LEC'), test.id('T1'), 16) RETURNING id INTO v_id;
    PERFORM test.put('W_T1_MATH', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_DB_EXAM'), test.id('T1'), 10) RETURNING id INTO v_id;
    PERFORM test.put('W_EXAM', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_G2_MATH'), test.id('T2'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_G2_MATH', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_T7'), test.id('T7'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_T7', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_G3_LAB'), test.id('T3'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_G3_LAB', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_G3_MATH'), test.id('T5'), 192) RETURNING id INTO v_id;
    PERFORM test.put('W_G3_MATH', v_id);
    INSERT INTO workload_assignment (curriculum_item_id, teacher_id, hours)
    VALUES (test.id('CI_G9'), test.id('T1'), 32) RETURNING id INTO v_id;
    PERFORM test.put('W_G9', v_id);

    -- Базові слоти розкладу (teacher_id, group_id, semester_id, subgroups заповнює тригер)
    INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
    VALUES (test.id('W_DB_LEC'), 1, 1, int4range(1, 3), test.id('R101')) RETURNING id INTO v_id;
    PERFORM test.put('SL_DB_LEC', v_id);
    INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
    VALUES (test.id('W_T1_MATH'), 1, 2, int4range(1, 2), test.id('R301')) RETURNING id INTO v_id;
    PERFORM test.put('SL_T1_MATH', v_id);
    INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
    VALUES (test.id('W_G2_MATH'), 1, 2, int4range(1, 3), test.id('R101')) RETURNING id INTO v_id;
    PERFORM test.put('SL_G2_MATH', v_id);
    INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
    VALUES (test.id('W_T7'), 5, 1, int4range(1, 3), test.id('R101')) RETURNING id INTO v_id;
    PERFORM test.put('SL_T7', v_id);
    INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
    VALUES (test.id('W_G9'), 1, 1, int4range(1, 3), test.id('R101')) RETURNING id INTO v_id;
    PERFORM test.put('SL_G9', v_id);
END $fx$;
