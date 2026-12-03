# Кеш планів: вебзастосунок без і з автоматичною підготовкою запитів (2026-12-03)

- Дані `large`; застосунок у режимі Development на `http://localhost:5085`, 5 ролей.
- Навантаження: `scripts/app-workload.ps1 -Iterations 20` (16 сторінок × 20 = 320 запитів сторінок),
  перед замірами — розігрів (3 ітерації: JIT, пул з'єднань, підготовка запитів).
- Статистика: `pg_stat_statements` (`track_planning = on`), лише ролі `tt_*` застосунку;
  знімки — `perf/app_snapshot.sh save`, таблиця `perf.statement_snapshot`.
- А — `Database:MaxAutoPrepare = 0` (кожен запит розбирається й планується заново);
  Б — `Database:MaxAutoPrepare = 50`, `AutoPrepareMinUsages = 2` (Npgsql готує запит на з'єднанні
  після 2-го виконання, далі PostgreSQL використовує кешований план).

## Підсумок (pg_stat_statements)

| Режим | Викликів | Планувань | Частка планувань | Планування, мс | Виконання, мс | Разом, мс |
|---|---:|---:|---:|---:|---:|---:|
| a_no_prepare | 2755 | 2075 | 75.3 % | 1285.3 | 4442.1 | 5727.4 |
| b_auto_prepare | 2425 | 66 | 2.7 % | 116.9 | 4108.5 | 4225.4 |

Різниця у викликах (330) — службові `SET LOCAL ROLE …`: у режимі А вони враховані як окремі
утиліти, у режимі Б — ні.

## Найдорожчі запити

| Запит (початок) | Роль | Викликів А / Б | Планувань А / Б | Сер. планування А → Б, мс | Сер. виконання А → Б, мс |
|---|---|---:|---:|---:|---:|
| `SELECT l.teacher_id, l.short_name, l.commission_id, c.name AS commissi` | tt_dispatcher | 20 / 20 | 20 / 4 | 1.630 → 0.358 | 77.521 → 56.464 |
| `SELECT id, login, display_name, role, teacher_id, group_id FROM fn_app` | tt_viewer | 5 / 5 | 5 / 2 | 0.034 → 0.013 | 196.409 → 197.868 |
| `WITH sem AS ( SELECT s.id, s.academic_year_id, y.name \|\| $2 \|\| s.term ` | tt_dispatcher | 21 / 21 | 21 / 22 | 0.946 → 1.035 | 29.870 → 29.300 |
| `SELECT teacher_id, academic_year_id, academic_year, rate, norm_hours, ` | tt_teacher | 61 / 61 | 61 / 0 | 1.252 → 0.000 | 8.314 → 8.940 |
| `SELECT * FROM ( SELECT l.id, l.lesson_date, l.status::text AS status, ` | tt_teacher | 61 / 61 | 61 / 0 | 5.020 → 0.000 | 1.071 → 0.796 |
| `SELECT DISTINCT t.id, t.short_name AS name FROM schedule_slot s JOIN t` | tt_dispatcher | 40 / 40 | 40 / 1 | 0.186 → 0.006 | 5.833 → 5.965 |
| `SELECT slot_id, semester_id, day_of_week, day_name, pair_no, starts_at` | tt_viewer | 20 / 20 | 20 / 4 | 2.558 → 0.544 | 5.592 → 6.522 |
| `SELECT workload_id, semester_id, academic_year_id, term, group_id, gro` | tt_teacher | 61 / 61 | 61 / 0 | 1.374 → 0.000 | 1.024 → 1.012 |
| `SELECT * FROM ( SELECT l.id, l.lesson_date, l.status::text AS status, ` | tt_dispatcher | 20 / 20 | 20 / 4 | 6.061 → 1.031 | 0.539 → 0.510 |
| `SELECT l.id, l.lesson_date, l.status::text AS status, l.status_name, l` | tt_student | 41 / 41 | 41 / 0 | 2.170 → 0.000 | 0.817 → 1.090 |
| `SELECT l.id, l.lesson_date, l.status::text AS status, l.status_name, l` | tt_dispatcher | 20 / 20 | 20 / 4 | 4.181 → 0.989 | 0.349 → 0.437 |
| `SELECT t.id, t.short_name, t.commission_id, round(t.rate * p.hours_per` | tt_dispatcher | 20 / 20 | 20 / 4 | 0.190 → 0.037 | 2.952 → 3.208 |

## Час сторінок (медіана 20 запитів, мс, з хоста — разом із рендерингом)

| Роль | Сторінка | А | Б |
|---|---|---:|---:|
| teacher | /cabinet | 72.0 | 61.0 |
| teacher | /cabinet?week=… (попередній) | 67.9 | 59.6 |
| teacher | /cabinet?week=… (наступний) | 66.6 | 58.4 |
| student | /student | 33.0 | 30.8 |
| student | /student?week=… | 36.3 | 31.0 |
| dispatcher | / | 50.1 | 48.9 |
| dispatcher | /timetable | 45.0 | 45.0 |
| dispatcher | /timetable?mode=Teacher | 47.3 | 45.7 |
| dispatcher | /journal | 32.3 | 25.8 |
| dispatcher | /journal?mode=Teacher | 45.3 | 38.8 |
| dispatcher | /workload | 57.2 | 61.1 |
| dispatcher | /workload/teachers | 245.8 | 237.2 |
| viewer | /timetable | 34.9 | 25.9 |
| viewer | /timetable?mode=Classroom | 50.0 | 41.0 |
| admin | /users | 19.1 | 18.1 |
| admin | /history | 18.3 | 14.4 |
