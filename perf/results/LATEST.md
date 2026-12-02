# Лабораторія оптимізації — прогін 2026-12-02_191345

- PostgreSQL 18.7 (Debian 18.7-1.pgdg13+5); work_mem = 4MB; shared_buffers = 256MB; effective_cache_size = 1GB; random_page_cost = 1.1; JIT = on; max_parallel_workers_per_gather = 2; track_io_timing = on
- Обсяг даних: lesson_occurrence = 1439984, schedule_slot = 94003, workload_assignment = 126035, teacher = 521, study_group = 896; розмір БД 243 MB
- Метод: для кожного варіанта 1 «холодний» запуск (після pg_buffercache_evict_all()) і 5 «теплих»; у таблиці — медіана теплих запусків. Буфери — 8 КБ сторінки.

## q1_commission_load_report

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_correlated_subqueries | 4937.21 | 4771.46–5029.79 | 4895.06 | ×1.0 | 7262082 | 148424 | 0 | Sort | — |
| 02_set_based | 109.57 | 101.64–121.31 | 155.95 | ×45.1 | 117244 | 7192 | 0 | Sort | — |
| 03_set_based_covering_index | 58.59 | 56.56–64.40 | 63.22 | ×84.3 | 1797 | 1732 | 0 | Sort | ix_perf_occurrence_date_cover (55 MB) |

## q2_free_rooms

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_not_in | 24.02 | 23.68–24.55 | 48.70 | ×1.0 | 7679 | 5279 | 0 | Sort | — |
| 02_not_exists | 25.61 | 23.89–29.64 | 46.54 | ×0.9 | 7679 | 5279 | 0 | Sort | — |
| 03_not_exists_partial_index | 0.95 | 0.83–1.13 | 1.48 | ×25.2 | 2081 | 61 | 0 | Sort | ix_perf_occurrence_active_date (30 MB) |

## q3_group_gaps

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_window_sort_spill | 545.47 | 525.44–554.13 | 580.65 | ×1.0 | 2018 | 11282 | 1213 | Aggregate | — |
| 02_window_work_mem | 573.89 | 566.25–703.59 | 746.07 | ×1.0 | 2018 | 11282 | 0 | Aggregate | — |
| 03_materialized_view_skip_scan | 224.11 | 204.28–232.70 | 282.45 | ×2.4 | 5678 | 4261 | 0 | Aggregate | perf.ix_perf_mv_group_lessons (54 MB), perf.mv_group_lessons (81 MB), perf.ux_perf_mv_group_lessons_id (30 MB) |

## q4_journal_paging

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_offset_no_index | 315.27 | 281.60–343.65 | 299.19 | ×1.0 | 3923 | 11282 | 6036 | Limit | — |
| 02_offset_btree_index | 43.03 | 41.60–45.53 | 48.90 | ×7.3 | 22790 | 1199 | 0 | Limit | ix_perf_occurrence_date_id (43 MB) |
| 03_keyset_btree_index | 1.76 | 1.53–2.09 | 1.63 | ×179.4 | 155 | 15 | 0 | Limit | ix_perf_occurrence_date_id (43 MB) |

## q5_semester_stats_brin

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_seq_scan | 36.12 | 33.49–37.51 | 43.11 | ×1.0 | 2838 | 10213 | 0 | Aggregate | — |
| 02_brin_index | 22.12 | 21.84–23.79 | 22.35 | ×1.6 | 523 | 515 | 0 | Sort | ix_perf_occurrence_date_brin (24 kB) |
| 03_btree_index | 20.79 | 20.54–22.74 | 23.46 | ×1.7 | 458 | 455 | 0 | Sort | ix_perf_occurrence_date_btree (10064 kB) |

## q6_scalar_function

| Варіант | Медіана, мс | Мін–макс, мс | Холодний, мс | Прискорення | Shared hit | Shared read (холодний) | Temp written | Кореневий вузол | Нові об'єкти |
|---|---:|---:|---:|---:|---:|---:|---:|---|---|
| 01_function_per_row | 67.21 | 60.03–71.33 | 62.31 | ×1.0 | 29160 | 92 | 0 | Sort | — |
| 02_set_based_naive_view | 142.68 | 140.28–145.23 | 143.60 | ×0.5 | 379197 | 907 | 0 | Sort | — |
| 03_estimable_view_range_join | 112.07 | 107.79–116.12 | 112.32 | ×0.6 | 190788 | 907 | 0 | Sort | — |
| 04_scalar_join_key | 3.58 | 3.50–3.86 | 4.28 | ×18.8 | 149 | 85 | 0 | Sort | — |


