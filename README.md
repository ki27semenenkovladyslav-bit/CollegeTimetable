# CollegeTimetable

Курсовий проєкт з дисципліни «Бази даних»: **розклад занять і педагогічне навантаження викладачів
коледжу** на PostgreSQL 18 з декларативним захистом від конфліктів розкладу, тригерами бізнес-логіки,
генератором великих обсягів даних, лабораторією оптимізації запитів (`EXPLAIN (ANALYZE, BUFFERS)`)
і вебзастосунком на ASP.NET Core MVC (.NET 10, Dapper).

Теоретичне питання: «Оптимізація запитів: план виконання та аналіз за допомогою EXPLAIN ANALYZE».

## Швидкий старт

Потрібні Docker Desktop, PowerShell і .NET SDK 10+. Локальний PostgreSQL / psql не потрібні.

```powershell
Copy-Item .env.example .env        # задати власні паролі
docker compose up -d               # PostgreSQL 18 на 127.0.0.1:5433
.\scripts\db-rebuild.ps1 -Scale small
.\scripts\db-test.ps1
```

Для замірів продуктивності:

```powershell
.\scripts\db-rebuild.ps1 -Scale large    # ~1,5 млн записів журналу занять, ~2 хвилини
.\scripts\perf-run.ps1                    # результати: perf/results/<час>/summary.md
```

## Вебзастосунок

Пароль БД для застосунку — у `src/Timetable.Web/appsettings.local.json` (файл не потрапляє в Git):

```json
{ "ConnectionStrings": { "Timetable": "Host=localhost;Port=5433;Database=timetable;Username=tt_app;Password=<TT_APP_PASSWORD з .env>" } }
```

```powershell
dotnet run --project src/Timetable.Web --launch-profile http     # http://localhost:5084
```

Демо-облікові записи: `admin`, `dispatcher`, `viewer`; пароль — `TT_WEB_PASSWORD` з `.env`
(створюються під час `db-rebuild`). Пароль перевіряє сама БД (bcrypt, `fn_app_login`).

| Сторінка | Що показує |
|---|---|
| Розклад | сітка групи / викладача / аудиторії; постановка заняття з підбором вільних придатних аудиторій; відмова БД 23P01 — з переліком конфліктних слотів (`fn_slot_conflicts`) |
| Навантаження | розподіл годин навчального плану між викладачами; помилки TT021–TT023 і попередження про перевищення норми ставки |
| Норми викладачів | `v_teacher_load`: норма, розподілено, у розкладі, фактично проведено |
| Викладачі, Групи, Аудиторії, Дисципліни | довідники (зміни — лише адміністратор); правила домену, CHECK і відкладених обмежень показуються у формах |
| Аналіз запитів | результати лабораторії зі схеми `perf`: заміри варіантів і порівняння дерев планів «до» / «після» |

Права перевіряються двічі: політиками ASP.NET Core і самою БД — кожна транзакція виконується з
`SET LOCAL ROLE tt_viewer | tt_dispatcher | tt_admin` за роллю користувача.

## Що всередині

| Каталог | Зміст |
|---|---|
| `db/schema/` | DDL: домени, 22 таблиці, обмеження `CHECK / UNIQUE / FK / EXCLUDE`, функції, 17 тригерів, представлення, ролі та права |
| `db/seed/` | довідники, словники ПІБ, шаблони навчальних планів 8 спеціальностей, генератор `seed.generate('small' \| 'large')` |
| `db/tests/` | 130 SQL-тестів бізнес-правил (власний мінімальний фреймворк) |
| `perf/` | лабораторія оптимізації: 6 запитів × 3–4 варіанти, автоматичні заміри, звіти |
| `src/` | `Timetable.Domain` (моделі), `Timetable.Data` (Npgsql + Dapper, Repository / Unit of Work), `Timetable.Web` (MVC) |
| `docs/` | [проєктування БД](docs/database-design.md), [коди помилок](docs/error-codes.md), [звіт з оптимізації](docs/perf-report.md) |
| `scripts/` | PowerShell-обгортки: перебудова БД, тести, psql, заміри |

## Обсяг даних

| Режим | Навчальні роки | Груп | Викладачів | Слотів розкладу | Записів журналу занять |
|---|---|---:|---:|---:|---:|
| `small` | 2025/26–2026/27 | 40 | 63 | 2 066 | 31 648 |
| `large` | 2014/15–2026/27 | 896 | 521 | 94 003 | 1 439 984 |

Усі дані проходять крізь ті самі обмеження й тригери, що й дані з інтерфейсу (генератор нічого не вимикає).

## MCP-сервери (Claude Code)

`.mcp.json` підключає `postgres` (Postgres MCP Pro, режим `restricted`, роль `tt_readonly`),
`context7` (документація бібліотек) і `playwright` (браузер для перевірки UI).
Для `postgres` потрібна змінна середовища з паролем read-only ролі (значення — з `.env`):

```powershell
[Environment]::SetEnvironmentVariable('TT_READONLY_PASSWORD', '<пароль з .env>', 'User')
```
