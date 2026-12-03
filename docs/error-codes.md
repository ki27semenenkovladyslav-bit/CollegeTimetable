# Коди помилок бізнес-правил

Тригери БД піднімають винятки з власними SQLSTATE класу `TT` (клас `T…` за стандартом SQL
відведений під коди, визначені реалізацією; PostgreSQL його не використовує). У полі
`CONSTRAINT` помилки передається ім'я правила, тож застосунок обробляє їх так само, як
порушення звичайних обмежень (`23505`, `23503`, `23P01`, `23514`).

| SQLSTATE | Правило (`CONSTRAINT`)            | Таблиця                | Зміст |
|----------|-----------------------------------|------------------------|-------|
| `TT001`  | `rule_semester_in_year`           | `semester`             | Семестр виходить за межі навчального року |
| `TT001`  | `rule_week_in_semester`           | `study_week`           | Тиждень виходить за межі семестру |
| `TT010`  | `rule_split_allowed`              | `curriculum_item`      | Вид заняття не може проводитися по підгрупах |
| `TT010`  | `rule_split_requires_subgroups`   | `curriculum_item`      | Поділ на підгрупи для групи без підгруп |
| `TT011`  | `rule_hours_per_pair`             | `curriculum_item`      | Аудиторні години не кратні тривалості пари |
| `TT012`  | `rule_group_studies_in_year`      | `curriculum_item`      | Група не навчається в цьому навчальному році |
| `TT013`  | `rule_curriculum_locked`          | `curriculum_item`      | Зміна виду/поділу рядка плану з розподіленим навантаженням |
| `TT020`  | `rule_workload_subgroup`          | `workload_assignment`  | Невідповідність поділу на підгрупи |
| `TT021`  | `rule_plan_hours`                 | `workload_assignment`, `curriculum_item` | Розподілено більше годин, ніж за планом |
| `TT022`  | `rule_teacher_employment`         | `workload_assignment`, `teacher` | Семестр не перетинається з періодом роботи викладача |
| `TT023`  | `rule_teacher_hard_limit`         | `workload_assignment`  | Річне навантаження > граничного (1,5 ставки = 1080 год) |
| `TT030`  | `rule_type_is_scheduled`          | `schedule_slot`        | Позааудиторна робота ставиться в сітку пар |
| `TT031`  | `rule_room_type`                  | `schedule_slot`        | Тип аудиторії не підходить для заняття |
| `TT032`  | `rule_room_capacity`              | `schedule_slot`        | Місткість аудиторії менша за чисельність групи / підгрупи |
| `TT033`  | `rule_max_pairs_per_day`          | `schedule_slot`        | Понад 5 пар на день для студента |
| `TT034`  | `rule_schedule_hours`             | `schedule_slot`        | Годин у розкладі більше, ніж у навантаженні |
| `TT040`  | `rule_occurrence_date`            | `lesson_occurrence`    | Дата не відповідає дню тижня / навчальному тижню / парності слоту |
| `TT041`  | `rule_teacher_employed_on_date`   | `lesson_occurrence`    | Викладач не працював у коледжі на дату заняття |
| `TT041`  | `rule_substitute_available`       | `lesson_occurrence`    | Замінювач — викладач за розкладом або зайнятий у цей час |
| `TT042`  | `rule_occurrence_not_future`      | `lesson_occurrence`    | Позначка «проведено / заміна» для заняття, що ще не відбулося |
| `TT050`  | `rule_subgroups_complete`         | `subgroup`             | У групи не 0 і не 2 підгрупи (відкладена перевірка) |
| `TT050`  | `rule_subgroups_sum`              | `subgroup`             | Сума студентів підгруп ≠ кількості студентів групи (відкладена) |
| `TT051`  | `rule_classroom_in_use`           | `classroom`            | Зміна місткості / типу ламає поточний розклад |
| `TT052`  | `rule_group_fits_rooms`           | `study_group`          | Нова чисельність групи не вміщується в аудиторії розкладу (відкладена) |
| `TT060`  | `rule_password_length`            | `app_user`             | Пароль коротший за 8 символів (функції керування обліковими записами) |
| `TT061`  | `rule_last_admin`                 | `app_user`             | Блокування, пониження чи видалення останнього активного адміністратора |
| `TT070`  | `rule_profile_owner`              | `app_user`             | Власні контакти чи фото без прив'язки облікового запису до викладача чи студента (`fn_app_set_my_*`) |

Попередження (не помилка): перевищення норми ставки `rate × 720` год — `RAISE WARNING`
у `fn_trg_workload_check`; статус видно також у `v_teacher_load.load_status`.

Стандартні коди, які варто обробляти разом із ними:

| SQLSTATE | Значення | Приклад обмеження |
|----------|----------|-------------------|
| `23P01`  | exclusion_violation — конфлікт у розкладі | `ex_slot_teacher`, `ex_slot_group`, `ex_slot_classroom` |
| `23505`  | unique_violation | `uq_curriculum_item`, `uq_workload`, `uq_app_user_login`, `uq_app_user_teacher` |
| `23503`  | foreign_key_violation | `fk_commission_head`, `fk_wa_subgroup`, `fk_occurrence_slot` |
| `23514`  | check_violation (у т. ч. домени) | `ck_person_name`, `ck_teacher_rate`, `ck_occurrence_substitute`, `ck_app_user_binding` |
| `42501`  | insufficient_privilege | спроба змінити дані без потрібної ролі |
| `42501`  | insufficient_privilege (RLS) | `new row violates row-level security policy` — викладач ставить статус, відмінний від «проведено» / «скасовано» (`p_occurrence_teacher_own`) |
