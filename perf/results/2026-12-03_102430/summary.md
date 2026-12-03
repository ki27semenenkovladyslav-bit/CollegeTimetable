# Лабораторія оптимізації — прогін 2026-12-03_102430

- PostgreSQL 18.7 (Debian 18.7-1.pgdg13+5); work_mem = 4MB; shared_buffers = 256MB; effective_cache_size = 1GB; random_page_cost = 1.1; JIT = on; max_parallel_workers_per_gather = 2; track_io_timing = on
- Обсяг даних: lesson_occurrence = 1439984, schedule_slot = 94003, workload_assignment = 126035, teacher = 521, study_group = 896; розмір БД 245 MB
- Метод: для кожного варіанта 1 «холодний» запуск (після pg_buffercache_evict_all()) і 5 «теплих»; у таблиці — медіана теплих запусків (окремо — медіана часу планування; прискорення — за часом виконання). Буфери — 8 КБ сторінки.

## q10_partition_pruning

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Планування, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_heap_seq_scan | 33.69 | 32.22–39.17 | 35.87 | 0.37 | ×1.0 | 2838 | 10213 | 0 | Aggregate | — |
| 02_partition_pruning | 22.87 | 21.14–25.61 | 23.28 | 0.41 | ×1.5 | 709 | 706 | 0 | Sort | — |
| 03_runtime_pruning | 17.22 | 17.01–17.70 | 29.29 | 0.98 | ×2.0 | 786 | 707 | 0 | Aggregate | — |
| 04_prepared_initial_pruning | 16.11 | 15.10–16.90 | 25.21 | 0.90 | ×2.1 | 784 | 706 | 0 | Aggregate | — |


