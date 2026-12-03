# Проєктування бази даних

## 1. Предметна область і ключові рішення

| Питання | Рішення |
|---|---|
| Чисельник / знаменник | Слот розкладу зберігає тижні діапазоном `int4range`: `[1,3)` щотижня, `[1,2)` чисельник, `[2,3)` знаменник. Парність тижня (`study_week.parity`) обчислюється з номера тижня. Оператор перетину `&&` в обмеженнях `EXCLUDE` робить «щотижня» конфліктом з будь-яким тижнем, але дозволяє чисельник і знаменник в одній клітинці. |
| Навчальні / ненавчальні тижні | `study_week.is_teaching` (сесія, практика); дата понеділка не зберігається (= `semester.starts_on + 7·(week_no − 1)`), щоб не порушувати 3НФ. |
| Підгрупи | Рівно 0 або 2 підгрупи на групу; сума студентів = студентам групи (відкладений тригер-обмеження). Підгрупи в навантаженні/розкладі — теж діапазоном: `[1,3)` вся група, `[1,2)` / `[2,3)` підгрупа. Пара всієї групи конфліктує з парою будь-якої підгрупи. |
| Поділ на підгрупи | `lesson_type.splittable / split_by_default`: лабораторні діляться за замовчуванням, практичні — за прапорцем у плані, лекції — ніколи. |
| Позааудиторні види роботи | `lesson_type.is_scheduled = false` (консультації, екзамени, курсові): враховуються в навантаженні, але не ставляться в сітку пар (тригер). |
| Норма навантаження | `policy.hours_per_rate = 720` год на 1,0 ставки; попередження понад `rate × 720`; жорстка межа `policy.hard_limit_hours = 720 × 1,5 = 1080` год на рік. |
| Пари | 1 пара = 2 академічні години; Пн–Пт (у БД `day_of_week` 1..6 на випадок робочих субот); максимум 5 пар на день для студента. |
| Шифр групи | Не зберігається: курс змінюється щороку, тож шифр (`4КІ1`) обчислюється у `v_group_year` з року вступу, абревіатури спеціальності й номера групи. |
| Факт проведення | `lesson_occurrence`: заняття слоту на конкретну дату; статуси заплановано / проведено / скасовано / заміна. Зберігається лише замінювач — фактичний викладач = `coalesce(substitute_teacher_id, slot.teacher_id)`. |
| Потокові лекції | Не моделюються (рішення на етапі планування). |

## 2. ER-діаграма

```mermaid
erDiagram
    cycle_commission ||--o{ teacher : "об'єднує"
    cycle_commission ||--o{ discipline : "відповідає за"
    teacher |o--o| cycle_commission : "голова (складений FK)"
    staff_position ||--o{ teacher : ""
    specialty ||--o{ study_group : ""
    study_group ||--o{ subgroup : "0 або 2"
    study_group ||--o{ student : "контингент"
    subgroup |o--o{ student : "складений FK"
    teacher ||--o| teacher_photo : "фото"
    student ||--o| student_photo : "фото"
    classroom |o--o{ teacher : "кабінет"
    teacher |o--o{ study_group : "куратор"
    room_type ||--o{ classroom : ""
    room_type |o--o{ discipline : "профільне приміщення"
    lesson_type ||--o{ lesson_type_room_type : ""
    room_type ||--o{ lesson_type_room_type : ""
    academic_year ||--|{ semester : ""
    semester ||--|{ study_week : ""
    semester ||--o{ curriculum_item : ""
    study_group ||--o{ curriculum_item : ""
    discipline ||--o{ curriculum_item : ""
    lesson_type ||--o{ curriculum_item : ""
    curriculum_item ||--o{ workload_assignment : "(id, semester_id, group_id)"
    subgroup |o--o{ workload_assignment : "(group_id, subgroup_no)"
    teacher ||--o{ workload_assignment : ""
    workload_assignment ||--o{ schedule_slot : "(id, teacher_id, group_id, semester_id, subgroups)"
    pair_slot ||--o{ schedule_slot : ""
    classroom ||--o{ schedule_slot : ""
    schedule_slot ||--o{ lesson_occurrence : ""
    teacher |o--o{ lesson_occurrence : "замінювач"

    teacher {
        int id PK
        person_name last_name
        person_name first_name
        smallint commission_id FK
        numeric rate "0.25..1.5"
        date hired_on
        date dismissed_on
        email_address email
        phone_ua phone
        smallint office_id FK
    }
    student {
        int id PK
        int group_id FK
        smallint subgroup_no "FK (group_id, subgroup_no)"
        person_name last_name
        text record_book_no "UNIQUE, РР-ННННН"
        date birth_date
        email_address email
        phone_ua phone
    }
    curriculum_item {
        int id PK
        smallint semester_id FK
        int group_id FK
        int discipline_id FK
        smallint lesson_type_id FK
        smallint hours
        bool by_subgroups
    }
    workload_assignment {
        int id PK
        int curriculum_item_id FK
        smallint semester_id "денорм."
        int group_id "денорм."
        smallint subgroup_no
        int teacher_id FK
        smallint hours
        int4range subgroups "generated"
    }
    schedule_slot {
        int id PK
        int workload_id FK
        int teacher_id "денорм."
        int group_id "денорм."
        smallint semester_id "денорм."
        int4range subgroups "денорм."
        smallint day_of_week
        smallint pair_no FK
        int4range weeks
        smallint classroom_id FK
    }
    lesson_occurrence {
        bigint id PK
        int slot_id FK
        date lesson_date
        lesson_status status
        int substitute_teacher_id FK
        text cancel_reason
    }
```

## 3. Нормалізація

Усі таблиці перебувають у **3НФ / НФБК**, за винятком двох свідомих, *контрольованих* денормалізацій:

1. `workload_assignment.semester_id, group_id` — функціонально залежать від `curriculum_item_id`.
2. `schedule_slot.teacher_id, group_id, semester_id, subgroups` — функціонально залежать від `workload_id`.

**Навіщо.** Обмеження `EXCLUDE USING gist` працюють у межах одного рядка таблиці: щоб декларативно
заборонити дві пари викладача / групи / аудиторії в одній клітинці, ці атрибути мають бути колонками
`schedule_slot`. Альтернатива — тригери з явними блокуваннями, які складніше довести коректними за
конкурентного доступу (`READ COMMITTED` бачить лише зафіксовані дані інших транзакцій).

**Чому це безпечно.** Денормалізовані колонки входять до **складених зовнішніх ключів**:
`(workload_id, teacher_id, group_id, semester_id, subgroups) → workload_assignment (id, teacher_id, …)`
з `ON UPDATE CASCADE`. Значення фізично не можуть розійтися з «джерелом»: зміна викладача в
навантаженні каскадно переноситься в розклад і заново перевіряється `EXCLUDE`. BEFORE-тригер
заповнює ці колонки автоматично, тож клієнт передає лише `workload_id`.

Похідні атрибути реалізовано генерованими колонками (`teacher.full_name`, `workload_assignment.subgroups`,
`policy.hard_limit_hours` — `STORED`; `study_week.parity`, `schedule_slot.week_kind`,
`academic_year.name` — `VIRTUAL`, нова можливість PostgreSQL 18), тобто без можливості розбіжностей.

## 4. Бізнес-правила та механізми їх забезпечення

| Правило | Механізм |
|---|---|
| Викладач / група (з підгрупами) / аудиторія не мають двох пар одночасно | `EXCLUDE USING gist` ×3 (`btree_gist` + діапазони тижнів і підгруп) |
| Навчальні роки, семестри, пари дзвінків не перетинаються | `EXCLUDE` за `daterange` / власним range-типом `time_range` |
| ПІБ — українською, з великої літери | домен `person_name` (регулярний вираз) |
| Голова комісії — член цієї комісії | складений FK `(head_teacher_id, id) → teacher (id, commission_id)`, `DEFERRABLE` |
| Підгрупа навантаження належить групі рядка плану | складений FK `(group_id, subgroup_no) → subgroup` |
| Одне закріплення викладача за рядком плану / підгрупою | `UNIQUE NULLS NOT DISTINCT` (PostgreSQL 15+) |
| 0 або 2 підгрупи, сума студентів | відкладений `CONSTRAINT TRIGGER` |
| Розподілені години ≤ плану; річне навантаження ≤ 1080 год | BEFORE-тригер з блокуваннями `FOR NO KEY UPDATE` (curriculum_item → teacher) |
| Тип і місткість аудиторії, ≤ 5 пар на день, години розкладу ≤ навантаження | BEFORE-тригер слоту (блокування навантаження й групи) |
| Те саме з боку аудиторії / групи | AFTER-тригер `classroom`, відкладений тригер `study_group` |
| Дата заняття відповідає слоту; заміни коректні; «проведено» — лише в минулому | STATEMENT-тригери з transition tables (масова перевірка одним запитом) |
| Аудит змін навантаження й розкладу | STATEMENT-тригери з transition tables, `SECURITY DEFINER` |
| Історію проведених занять не можна видалити | FK `lesson_occurrence → schedule_slot` без каскаду |
| Причина скасування — лише в скасованого заняття, 1–200 символів | `CHECK ck_occurrence_cancel_reason` (скидання статусу очищає причину) |

Повний перелік кодів помилок — у [error-codes.md](error-codes.md); перевірка кожного правила —
у `db/tests/*.sql` (254 тести).

## 5. Ролі та права

П'ять ролей застосунку за принципом найменших привілеїв. Застосунок підключається одним логіном
`tt_app` і на кожну транзакцію вмикає роль користувача (`SET LOCAL ROLE tt_<роль>`), тож межі
інтерфейсу ще раз перевіряє сама БД.

| Роль | Права |
|---|---|
| `tt_owner` | власник об'єктів (DDL) |
| `tt_viewer` | лише `SELECT` публічних даних: розклад (`v_timetable`), заняття журналу (`v_lesson`), довідники; у `teacher` — лише ПІБ і комісія, у `lesson_occurrence` — без приміток і причини скасування (колонкові права; причину показує `v_lesson`) |
| `tt_student` | = `tt_viewer` (лише `SELECT`); група — з облікового запису (`fn_app_group_id()`), дисципліни з викладачами — `v_group_discipline` без годин; пошта й кабінет викладачів; ПІБ і фото одногрупників (RLS), власний профіль — `v_my_student` |
| `tt_teacher` | `tt_viewer` + «свої» представлення `v_my_load`, `v_my_workload` + `UPDATE (status, cancel_reason)` журналу; рядки обмежує RLS; контакти колег; ПІБ і фото студентів груп, де веде заняття (RLS) |
| `tt_dispatcher` | `SELECT` усього (крім облікових записів) + DML на план, навантаження, розклад, журнал |
| `tt_admin` | `tt_dispatcher` + DML на довідники, календар, групи, аудиторії; `UPDATE` політики; облікові записи; схема `perf` |
| `tt_app` (логін) | член усіх п'яти ролей — підключення вебзастосунку |
| `tt_readonly` (логін) | `SELECT` усього, крім облікових записів, + `pg_read_all_stats`; `default_transaction_read_only = on`, `statement_timeout = 60s` |

**Облікові записи** (`app_user`): роль — enum `app_role`; викладач прив'язаний до `teacher`
(`teacher_id`, один запис на викладача — `UNIQUE`), студент — до `study_group` (`group_id`);
`CHECK ck_app_user_binding` вимагає прив'язку для цих ролей і забороняє її іншим. Зовнішні ключі
`ON DELETE SET NULL` узгоджено з `CHECK` тригером `trg_app_user_unbound`: запис, що втратив
прив'язку, стає «переглядачем» і блокується. Правило `TT061` не дає заблокувати, понизити чи
видалити останнього активного адміністратора. Хеш пароля (bcrypt) не читає жодна роль: адміністратор
змінює роль, прив'язку й активність напряму (колонкові права `UPDATE`), а паролі — лише через
`SECURITY DEFINER`-функції (`fn_app_create_user`, `fn_app_set_password`).

**Ідентичність і RLS.** На початку транзакції застосунок також виконує
`set_config('timetable.app_user', <логін>, true)`. Функції `fn_app_teacher_id()` / `fn_app_group_id()`
(`SECURITY DEFINER`) повертають прив'язку активного облікового запису. На них спираються:

- політика RLS `p_occurrence_teacher_own` на `lesson_occurrence`: викладач змінює лише власні
  заняття (слот з його `teacher_id`), окрім уже переданих на заміну й старших за вікно журналу
  `policy.journal_edit_days` (14 днів; межу дає `fn_journal_edit_from()`), і лише на «проведено» /
  «скасовано» (`WITH CHECK`); чуже або «закрите» заняття для нього «не існує» (`UPDATE` 0 рядків);
- представлення `v_my_load`, `v_my_workload` (`security_barrier`) — власне навантаження;
  до `workload_assignment`, `v_teacher_load` і ставок інших викладачів `tt_teacher` доступу не має.

Диспетчер і адміністратор мають політику на всі рядки (`p_occurrence_staff`), читання — усім
(`p_occurrence_read`). Власник таблиці (тригери, представлення) і суперкористувач (генератор, тести)
RLS обходять. Ідентичність передає застосунок — RLS захищає від помилок у його коді (забутий фільтр),
а не від довільного SQL: прямого доступу до БД користувачі не мають.

**Особи й персональні дані.** Контакти — домени `email_address` (нижній регістр) і `phone_ua`
(`+380XXXXXXXXX`). Контингент `student` пов'язаний з групою, а підгрупа — складеним FK
`(group_id, subgroup_no) → subgroup` з `ON DELETE SET NULL (subgroup_no)` (PostgreSQL 15+): скасування поділу
обнуляє лише номер підгрупи. Обліковий запис студента може вказувати на конкретну особу: складений FK
`(student_id, group_id) → student (id, group_id)` з `ON UPDATE CASCADE` — переведення студента в іншу групу
переносить і обліковий запис. Фото — окремі таблиці 1:1 (`teacher_photo`, `student_photo`), щоб `bytea` не
читалося з основними рядками; `CHECK` дозволяє лише JPEG / PNG / WebP і перевіряє **сигнатуру вмісту**
(«магічні байти»), розмір — до 512 КБ. Межі видимості: контакти викладачів — колонкові права
(студенту — пошта й кабінет, викладачу — ще й телефон), контингент і фото студентів — RLS
(`p_student_classmates`: своя група; `p_student_taught`: групи з `fn_app_teacher_groups()`); залікова
книжка, дата народження й контакти студентів — лише навчальна частина, власні — через `v_my_student`.
Власні контакти й фото викладач і студент змінюють `SECURITY DEFINER`-функціями `fn_app_set_my_contacts`,
`fn_app_set_my_photo`, `fn_app_delete_my_photo` — вони змінюють лише рядок поточної особи (`TT070`, якщо
обліковий запис не прив'язано до особи).

**Аудит облікових записів.** Тригер `fn_trg_app_user_audit` (statement-level, transition tables) пише в
`change_log` створення, зміну ролі, прив'язки, імені, блокування й видалення облікових записів. Скидання
пароля фіксується позначкою `password: ••• → змінено` — bcrypt-хеш у журнал не потрапляє. Оновлення лише
`last_login_at` (кожен вхід) не аудіюється.

**Конкурентний доступ** перевіряє `db/tests/90_concurrency_tests.sql`: два справжні сеанси (через `dblink`
у тестовій БД). Сеанс А змінює дані й тримає транзакцію відкритою, сеанс Б виконує конфліктну зміну.
Тест фіксує, що Б **чекає на блокування** (`wait_event_type = Lock`), а потім отримує правильний результат:

- дві постановки в ту саму аудиторію й час: після `COMMIT` А — `23P01 ex_slot_classroom`, після `ROLLBACK`
  А — заняття Б зберігається (EXCLUDE чекає на рішення транзакції, що конфліктує);
- одночасне навантаження одного викладача понад межу: тригер блокує рядок викладача `FOR NO KEY UPDATE`,
  тож Б бачить зафіксовані години А і отримує `TT023` (без блокування обидва побачили б «800 год» і разом
  перевищили б межу — «втрачене оновлення»);
- одночасний розподіл того самого рядка плану: блокування рядка плану — `TT021`;
- у жодному сценарії немає `deadlock`: тригери блокують рядки у фіксованому порядку
  (`curriculum_item → teacher`, `workload_assignment → study_group`).

**Історія змін.** Представлення `v_change_log` подає аудит `change_log` людиночитано: розділ, дія,
опис запису (заняття — дата, пара, група, дисципліна, викладач; слот — день і пара; закріплення —
викладач і дисципліна) і різниця версій `fn_jsonb_diff(old, new)` у форматі «поле: було → стало».
Рядок розкладу підтягується `LATERAL (… OFFSET 0)` — прийом із лабораторії (Q8).

Тригерні функції, яким потрібні блокування рядків довідників або повна картина журналу
(`fn_trg_occurrence_validate` — щоб RLS не приховувала від перевірки чужі заміни), виконуються як
`SECURITY DEFINER` з фіксованим `search_path`; журнал змін (`change_log`, тепер і для змін статусу
занять) напряму не доступний для запису жодній ролі застосунку.

## 6. Виявлені особливості PostgreSQL 18 (корисні для записки)

- Віртуальні генеровані колонки не підтримують вирази над користувацькими типами (доменами) —
  `teacher.full_name` зроблено `STORED`.
- Конструктори range-типу належать суперкористувачу, а не власнику типу: після
  `REVOKE EXECUTE … FROM PUBLIC` `ANALYZE` (виконується від імені власника таблиці) не міг
  обчислити вираз індексу `EXCLUDE` — права конструкторам повернуто явно.
- `autovacuum` не аналізує тимчасові таблиці й не бачить незафіксованих рядків: після масової
  вставки в межах однієї транзакції потрібен явний `ANALYZE`, інакше планувальник обирає вкладені
  цикли (у генераторі це давало зростання часу з 4 с до 60 с на семестр).
