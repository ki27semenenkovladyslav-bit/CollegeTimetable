# CLAUDE.md — CollegeTimetable

Курсовий проєкт з дисципліни «Бази даних» (VII семестр).
**Тема:** «Розклад занять і педагогічне навантаження викладачів коледжу».
**Теоретичне питання:** «Оптимізація запитів: план виконання та аналіз за допомогою EXPLAIN ANALYZE».
**Виконавець:** Семененко Владислав, група 4КІ1, спеціальність 123 «Комп'ютерна інженерія».

## Пріоритети (обов'язково)

1. **База даних — головний результат проєкту.** Декларативна цілісність, тригери, функції, генерація
   великих обсягів даних, глибока оптимізація запитів через `EXPLAIN (ANALYZE, BUFFERS)`.
   Етапи 1–4 (інфраструктура → схема й тести → дані → лабораторія оптимізації) завершуються ДО вебінтерфейсу.
2. **Вебінтерфейс — пізніше** (ASP.NET Core MVC, `net10.0`, Dapper з відкритим SQL, шари Repository / UnitOfWork).
   Дизайн — **власний сучасний стиль «дошка розкладу й журнал»** зі світлою й темною темами, без CSS/JS-фреймворків
   і без емодзі (іконки — лише SVG). Візуальний стиль і CSS з `../Education`
   **не переносити**. `../Education` (курсова за 3 курс) — лише read-only референс структури шарів
   Repository / UnitOfWork; нічого в ній не змінювати.

## Структура

```
db/schema/     DDL: 00 ролі кластера, 01 база, 10 розширення, 20 довідники, 30 план і навантаження,
               40 розклад і журнал, 50 функції, 60 тригери, 70 представлення, 80 права; build.sql — збирання
db/seed/       10 довідникові дані, 20 словники ПІБ, 30 шаблони планів, 40 генератор (seed.generate)
db/tests/      SQL-тести бізнес-правил (власний мінімальний фреймворк, схема test)
db/scripts/    rebuild.sh, test.sh — виконуються ВСЕРЕДИНІ контейнера
perf/          лабораторія оптимізації: queries/<qN>/NN_*.sql (+ .up/.down/.setup), run.sh, results/
scripts/       PowerShell-обгортки для хоста
docs/          проєктування БД, коди помилок, звіт з оптимізації
docker/initdb/ ініціалізація тому при першому запуску контейнера
```

## Команди (PowerShell, з кореня проєкту)

```powershell
docker compose up -d --build              # PostgreSQL 18 (127.0.0.1:5433; 5432 зайнятий іншим проєктом) + web на :8080
docker compose up -d db                   # лише БД (розробка через dotnet run)
.\scripts\db-rebuild.ps1 -Scale small     # схема + дані: small (секунди) | large (~1,5 млн занять) | none
.\scripts\db-test.ps1                     # тести бізнес-правил у тимчасовій БД timetable_test
.\scripts\db-psql.ps1                     # psql у контейнері (локальний psql не потрібен)
.\scripts\perf-run.ps1 -Runs 5            # лабораторія: усі варіанти запитів, результати в perf/results/
```

У Git Bash перед `docker compose exec … /db/...` ставити `MSYS_NO_PATHCONV=1`, інакше шляхи
перетворюються на Windows-шляхи.

## Конвенції БД

- PostgreSQL 18, база `timetable`, схема `timetable`; `search_path = timetable, ext, public`;
  розширення (btree_gist, pg_trgm, pg_stat_statements, pg_buffercache) — у схемі `ext`.
- Колація бази — ICU `uk-UA` (правильний порядок Є, І, Ї, Ґ).
- Ідентифікатори — англійською `snake_case`; описи — `COMMENT ON` українською.
- PK — `id` (identity), FK — `<entity>_id`. Імена: `pk_ / fk_ / uq_ / ck_ / ex_ (EXCLUDE) / ix_ / st_ (CREATE STATISTICS)`,
  тригери `trg_`, функції `fn_`, тригерні функції `fn_trg_`.
- Об'єкти створює роль `tt_owner` (`SET ROLE` у `build.sql`). П'ять ролей застосунку:
  `tt_viewer ⊂ tt_student, tt_teacher, tt_dispatcher`, `tt_dispatcher ⊂ tt_admin`; логіни `tt_app`
  (застосунок, член усіх п'яти) і `tt_readonly` (аналітика / MCP). Публічне читання (`tt_viewer`) —
  білий список таблиць і колонок; нові таблиці до нього додаються явно (`80_security.sql`).
- Ідентичність користувача в транзакції — `timetable.app_user`; прив'язку повертають
  `fn_app_teacher_id()` / `fn_app_group_id()`. Журнал занять захищено RLS (викладач — лише власні
  заняття у вікні `policy.journal_edit_days`, лише «проведено» / «скасовано»); «мої» дані викладача —
  представлення `v_my_*`; аудит для сторінки «Історія змін» — `v_change_log`.
- Кодування — UTF-8, закінчення рядків — LF; `*.ps1` — UTF-8 з BOM і CRLF (див. `.editorconfig`, `.gitattributes`).

## Принципи цілісності

- Правило, що виражається декларативно (домен, CHECK, FK, UNIQUE, EXCLUDE), виражається декларативно.
  Тригери — лише для правил над кількома таблицями та агрегатами.
- Денормалізація — тільки контрольована: складений FK з `ON UPDATE CASCADE`
  (`workload_assignment` → `schedule_slot`); денормалізовані колонки заповнюють BEFORE-тригери.
- Між-табличний інваріант захищається з обох боків (приклад: місткість аудиторії перевіряється і при
  постановці заняття, і при зміні аудиторії / чисельності групи).
- Агрегатні правила блокують «батьківський» рядок `FOR NO KEY UPDATE` у фіксованому порядку:
  `curriculum_item → teacher` (навантаження), `workload_assignment → study_group` (розклад).
- Помилки бізнес-правил: власні SQLSTATE класу `TT` + ім'я правила в полі `CONSTRAINT`
  (`docs/error-codes.md`). Коди не змінювати без оновлення документації та тестів.
- Будь-яка зміна схеми супроводжується тестом у `db/tests/`; `.\scripts\db-test.ps1` має бути зеленим.

## Лабораторія оптимізації

- Базова схема містить лише PK / UNIQUE / EXCLUDE та індекси FK, потрібні для цілісності.
  Індекси «під запити» на `lesson_occurrence` з'являються ТІЛЬКИ через `perf/queries/*/NN_*.up.sql`
  із замірами до/після.
- Варіанти запиту незалежні: `run.sh` застосовує `.up.sql` перед замірами варіанта і `.down.sql` після.
- Заміри — на даних `large` після `VACUUM (ANALYZE)`; результати (`perf/results/<час>/`) комітяться,
  інтерпретація — у `docs/perf-report.md`.
- Запити застосунку з ролями: `NN_*.setup.psql` вмикає роль та `timetable.app_user`; DML-варіант
  виконується в транзакції без `COMMIT` (setup починає `BEGIN`) — після `EXPLAIN ANALYZE` psql
  завершується, зміни відкочуються. Звіт прогону містить і медіану часу планування.
- Генератор даних НЕ обходить обмеження (жодного `session_replication_role` чи вимкнення тригерів).

## Вебзастосунок (`src/`)

- `Timetable.Domain` — моделі рядків для Dapper (`{ get; init; }`, snake_case → PascalCase через
  `MatchNamesWithUnderscores`); `Timetable.Data` — Npgsql 10 + Dapper, `UnitOfWork` і репозиторії з
  відкритим SQL; `Timetable.Web` — ASP.NET Core MVC (`net10.0`), cookie-автентифікація.
- Пакети — лінійки .NET 10 (Npgsql 10.x). Npgsql 11 тягне залежності .NET 11 — не оновлювати.
- Автопідготовка запитів Npgsql (кеш планів): `Database:MaxAutoPrepare` / `AutoPrepareMinUsages` в
  `appsettings.json`; 0 — вимкнено (для порівняльних замірів, `perf/app_snapshot.sh`).
- `UnitOfWork`: одна транзакція на запит; на старті — `SET LOCAL ROLE tt_<роль>` і
  `set_config('timetable.app_user', <логін>)` (аудит). Зміни — лише через `ExecuteGuardedAsync` /
  `ScalarGuardedAsync` (SAVEPOINT): після відмови БД транзакція придатна для подальших запитів.
- Помилки БД перекладає `DbErrorTranslator` (SQLSTATE + ім'я обмеження → повідомлення); у формі
  показується й технічний код (`23P01 · ex_slot_teacher`). Правила НЕ дублюються в C#: перевіряє БД.
- Ролі застосунку й політики: `admin` (усе + довідники, «Користувачі», «Історія змін», «Аналіз запитів» — `Admin`),
  `dispatcher` (навантаження, розклад, журнал — `EditSchedule`), `teacher` («Мій кабінет» — `Teacher`),
  `student` («Моя група» — `Student`), `viewer` (сітка груп і аудиторій — `ViewTimetable`). Меню — за роллю:
  бічне меню з групами «Навчальна частина» / «Довідники» / «Адміністрування», підрозділами (`.nav-item` /
  `.nav-sub`, режими `?mode=`) і лічильниками; згортається до іконок, на вузькому екрані — висувна панель.
  «Огляд» не дублює меню посиланнями — лише стан дня й семестру.
- Особи: профіль викладача `/people/teacher/{id}`, контингент `/people/group/{id}`, фото `/photos/{teacher|student}/{id}`
  і `/photos/me` (немає фото — SVG-аватар з ініціалів, `Avatars`; кеш `no-cache` + ETag). Поля профілю запитуються
  за роллю (`PeopleRepository.TeacherAsync`), бо зайва колонка дасть 42501. Фото в браузері обрізається до 480 px
  (`input[data-photo]` у `site.js`); власні контакти й фото — лише через `fn_app_set_my_*`. Реальних фото з інтернету
  не використовувати.
- Час — завжди київський (`Infrastructure/Kyiv.cs`: `Kyiv.Now`, `Kyiv.Today`, `.ToKyiv()` для timestamptz), а не
  годинник сервера.
- UI-атрибути: `[data-card]` + `data-*` — картка заняття; `form[data-ajax]` — відправка у фоні з підміною
  `tr[data-lesson-id]` / `.lesson[data-lesson-id]` з відповіді сервера; `select` з понад 12 варіантів або
  `[data-search]` — список із пошуком; `[data-print-scope]` — друк лише блоку; `[data-tour]` — демо-тур.
- Адаптивність (`site.css`, розділ «адаптивність»): меню `position: fixed; top: 0; bottom: 0` (на всю висоту
  без обчислень `100vh`), `.workspace` зсунута на `--side-w`; вміст — `--content-max` по центру. Межі:
  ≤ 1000 px — висувне меню, ≤ 760 px — телефон, ≤ 720 px — таблиці-картки (`.table-cards`, підписи `data-label`
  ставить `ui.js` із заголовків) і список днів (`.agenda` будує `ui.js` із `table.grid`). Нова таблиця
  отримує картки автоматично, якщо має `<thead>`. «Нещодавні» зберігаються окремо для кожного облікового запису.
- `UiData` (кеш `IMemoryCache`) — дані оболонки: лічильники меню (`DashboardRepository.CountersAsync`),
  розклад дзвінків, тиждень, найбільше навантаження. `UiCache.Reset()` у middleware після кожного
  не-GET запиту — лічильники одразу актуальні після дії. Запити дня — через `uq_occurrence`
  (слоти семестру на день тижня), події дня — LATERAL-шаблон із лабораторії (~10–17 мс).
- Cookie звіряється з БД на кожному запиті (`fn_app_session`, `AppClaims.ValidateAsync`): блокування
  діє одразу, зміна ролі — з наступного запиту. Викладач і студент визначаються лише через БД
  (`fn_app_teacher_id()` / `fn_app_group_id()`), а не параметри запиту.
- Швидкий демо-вхід — лише за `Demo:Enabled` (`appsettings.Development.json`; у Docker — `TT_WEB_DEMO`):
  `Demo:Password` (= `TT_WEB_PASSWORD`) в `appsettings.local.json` або змінна `Demo__Password`;
  пароль у браузер не потрапляє, перевіряє його БД.
- Причина скасування (`lesson_occurrence.cancel_reason`) закрита колонковими правами для публічних
  ролей — читати її лише через `v_lesson` (у запиті замін — `NULL`: заміна не буває скасованою).
- Експорт тижня в iCalendar — `Infrastructure/ICalendar.cs` (UTC з Europe/Kyiv, екранування й
  згортання рядків за RFC 5545); дії `Cabinet/Ics`, `Student/Ics`.
- Docker: `src/Timetable.Web/Dockerfile`, контекст `src/`; `src/.dockerignore` виключає
  `appsettings.local.json` — секрети лише змінними середовища з `.env` (`ConnectionStrings__Timetable`).
- Дизайн «дошка розкладу й журнал» (`wwwroot/css/site.css`): токени двох тем — `:root` і `[data-theme="dark"]`;
  світла тема — «журнал на столі» (сірий стіл, білі аркуші, світле меню; темні лише пластини табло), темна — меню кольору
  обкладинки журналу; синє чорнило — акцент, «червона ручка» — скасування й помилки. Меню, герой огляду, табло й екран
  входу беруть кольори з токенів `--side-*` / `--board-*`, а не з жорстко заданих значень.
  Шрифти системні (Windows, працює офлайн): Bahnschrift — заголовки й цифри, Segoe UI Variable — текст.
  Нові кольори — лише через токени, щоб обидві теми лишались узгодженими.
- Іконки — SVG-спрайт `Views/Shared/_Icons.cshtml`, у розмітці `<icon name="calendar" />` (`IconTagHelper`).
- `ui.js` — оболонка: тема (світла / темна / як у системі, `localStorage`), згортання меню, палітра команд
  (`Ctrl+K` або `/`; пункти — меню, `[data-command]` сторінки, налаштування), тости з `TempData`
  (успіх зникає сам, помилки — ні), «дзвінок» (`BellViewComponent`: поточна пара за київським часом,
  клітинка «зараз» у сітці через `tr[data-pair]` + `td.today`), клавіші ← → (`[data-nav-prev]` / `[data-nav-next]`),
  друк (`[data-print]`, завжди у світлій темі), підрозділи меню, «Нещодавні», кругова зміна теми.
- `fx.js` — ефекти: табло з перекидними цифрами (`[data-flap]`, `.card .value`, годинник `[data-clock]`),
  3D-нахил (`.tilt`), поява блоків (`.rv` — keyframes, а не transition, щоб не конфліктувати з нахилом;
  поріг видимості 0, щоб високі таблиці теж з'являлися), «розкладання» занять, паралакс (`[data-parallax]`),
  «пігулка» меню, хвиля від натискання, смужка завантаження. `prefers-reduced-motion` вимикає все.
  `site.js` і `plan.js` — логіка сторінок. Сторінки працюють і без JavaScript; текст із даних — лише
  через `textContent`.
- Пароль БД — у `src/Timetable.Web/appsettings.local.json` (у `.gitignore`); запуск:
  `dotnet run --project src/Timetable.Web --launch-profile http` → http://localhost:5084.

## Безпека

- `.env` не комітиться (паролі лише там); `.env.example` — шаблон.
- MCP-сервер `postgres` підключається під `tt_readonly` (read-only, `statement_timeout = 60s`);
  пароль береться зі змінної середовища `TT_READONLY_PASSWORD`.
