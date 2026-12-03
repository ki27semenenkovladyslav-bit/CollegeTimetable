# Лабораторія оптимізації — прогін 2026-12-03_105927

- PostgreSQL 18.7 (Debian 18.7-1.pgdg13+5); work_mem = 4MB; shared_buffers = 256MB; effective_cache_size = 1GB; random_page_cost = 1.1; JIT = on; max_parallel_workers_per_gather = 2; track_io_timing = on
- Обсяг даних: lesson_occurrence = 1439984, schedule_slot = 94003, workload_assignment = 126035, teacher = 521, study_group = 896; розмір БД 244 MB
- Метод: для кожного варіанта 1 «холодний» запуск (після pg_buffercache_evict_all()) і 5 «теплих»; у таблиці — медіана теплих запусків (окремо — медіана часу планування; прискорення — за часом виконання). Буфери — 8 КБ сторінки.

## q11_extended_statistics

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Планування, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_independent_columns | 66.97 | 63.32–73.68 | 69.37 | 0.92 | ×1.0 | 200756 | 10340 | 0 | Limit | — |
| 02_dependencies | 62.22 | 59.39–67.17 | 71.74 | 1.13 | ×1.1 | 200756 | 10340 | 0 | Limit | — |
| 03_mcv_default_target | 71.84 | 64.97–77.76 | 74.87 | 0.91 | ×0.9 | 200756 | 10340 | 0 | Limit | — |
| 04_mcv_target_10000 | 47.02 | 42.38–53.55 | 59.50 | 1.32 | ×1.4 | 3985 | 11307 | 0 | Limit | — |


