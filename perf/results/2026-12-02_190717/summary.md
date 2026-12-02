# Лабораторія оптимізації — прогін 2026-12-02_190717

- PostgreSQL 18.7 (Debian 18.7-1.pgdg13+5); work_mem = 4096kB; shared_buffers = 327688kB; effective_cache_size = 1310728kB; random_page_cost = 1.1; JIT = on; max_parallel_workers_per_gather = 2; track_io_timing = on
- Обсяг даних: lesson_occurrence = 1439984, schedule_slot = 94003, workload_assignment = 126035, teacher = 521, study_group = 896; розмір БД 243 MB
- Метод: для кожного варіанта 1 «холодний» запуск (після pg_buffercache_evict_all()) і 5 «теплих»; у таблиці — медіана теплих запусків. Буфери — 8 КБ сторінки.

## q1_commission_load_report

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_correlated_subqueries | 4751.47 | 4716.14–4872.27 | 4903.76 | ×1.0 | 7251542 | 148055 | 0 | Sort | — |
| 02_set_based | 105.22 | 98.87–120.86 | 153.68 | ×45.2 | 117244 | 7192 | 0 | Sort | — |
| 03_set_based_covering_index | 58.56 | 57.02–65.71 | 71.68 | ×81.1 | 1797 | 1732 | 0 | Sort | ix_perf_occurrence_date_cover (55 MB) |

## q2_free_rooms

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_not_in | 26.15 | 25.93–35.01 | 67.98 | ×1.0 | 7679 | 5279 | 0 | Sort | — |
| 02_not_exists | 26.08 | 24.51–27.21 | 54.71 | ×1.0 | 7679 | 5279 | 0 | Sort | — |
| 03_not_exists_partial_index | 0.95 | 0.85–1.00 | 1.31 | ×27.6 | 2081 | 61 | 0 | Sort | ix_perf_occurrence_active_date (30 MB) |

## q3_group_gaps

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_window_sort_spill | 88.74 | 85.52–90.68 | 89.35 | ×1.0 | 3995 | 11285 | 0 | Aggregate | — |
| 02_window_work_mem | 88.37 | 84.92–97.33 | 94.15 | ×1.0 | 3995 | 11285 | 0 | Aggregate | — |
| 03_materialized_view_skip_scan | 38.45 | 37.44–40.59 | 46.79 | ×2.3 | 3452 | 1687 | 0 | Aggregate | perf.ix_perf_mv_group_lessons (54 MB), perf.mv_group_lessons (80 MB), perf.ux_perf_mv_group_lessons_id (30 MB) |

## q4_journal_paging

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_offset_no_index | 290.70 | 278.54–304.76 | 294.96 | ×1.0 | 3923 | 11282 | 6037 | Limit | — |
| 02_offset_btree_index | 42.38 | 41.62–45.65 | 48.81 | ×6.9 | 22790 | 1199 | 0 | Limit | ix_perf_occurrence_date_id (43 MB) |
| 03_keyset_btree_index | 1.58 | 1.49–1.71 | 1.85 | ×184.0 | 155 | 15 | 0 | Limit | ix_perf_occurrence_date_id (43 MB) |

## q5_semester_stats_brin

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_seq_scan | 34.98 | 34.32–38.70 | 37.25 | ×1.0 | 2838 | 10213 | 0 | Aggregate | — |
| 02_brin_index | 22.69 | 22.34–24.03 | 22.13 | ×1.5 | 523 | 515 | 0 | Sort | ix_perf_occurrence_date_brin (24 kB) |
| 03_btree_index | 20.93 | 19.74–22.06 | 21.88 | ×1.7 | 458 | 455 | 0 | Sort | ix_perf_occurrence_date_btree (10064 kB) |

## q6_scalar_function

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_function_per_row | 57.88 | 56.18–58.29 | 59.08 | ×1.0 | 29156 | 91 | 0 | Sort | — |
| 02_set_based_join | 136.60 | 135.33–145.96 | 154.91 | ×0.4 | 379125 | 895 | 0 | Sort | — |


