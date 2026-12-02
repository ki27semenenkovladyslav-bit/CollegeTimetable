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

Повний перелік кодів помилок — у [error-codes.md](error-codes.md); перевірка кожного правила —
у `db/tests/*.sql` (112 тестів).

## 5. Ролі та права

| Роль | Права |
|---|---|
| `tt_owner` | власник об'єктів (DDL) |
| `tt_viewer` | `SELECT` на всі таблиці й представлення |
| `tt_dispatcher` | + DML на план, навантаження, розклад, журнал занять |
| `tt_admin` | + DML на довідники, календар, групи, аудиторії; `UPDATE` політики |
| `tt_app` (логін) | член `tt_admin` — підключення вебзастосунку |
| `tt_readonly` (логін) | член `tt_viewer` + `pg_read_all_stats`; `default_transaction_read_only = on`, `statement_timeout = 60s` |

Тригерні функції, яким потрібні блокування рядків довідників, виконуються як `SECURITY DEFINER`
з фіксованим `search_path`; журнал змін напряму не доступний для запису жодній ролі застосунку.

## 6. Виявлені особливості PostgreSQL 18 (корисні для записки)

- Віртуальні генеровані колонки не підтримують вирази над користувацькими типами (доменами) —
  `teacher.full_name` зроблено `STORED`.
- Конструктори range-типу належать суперкористувачу, а не власнику типу: після
  `REVOKE EXECUTE … FROM PUBLIC` `ANALYZE` (виконується від імені власника таблиці) не міг
  обчислити вираз індексу `EXCLUDE` — права конструкторам повернуто явно.
- `autovacuum` не аналізує тимчасові таблиці й не бачить незафіксованих рядків: після масової
  вставки в межах однієї транзакції потрібен явний `ANALYZE`, інакше планувальник обирає вкладені
  цикли (у генераторі це давало зростання часу з 4 с до 60 с на семестр).
