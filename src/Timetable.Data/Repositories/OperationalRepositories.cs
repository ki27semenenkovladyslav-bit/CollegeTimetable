using Timetable.Domain;

namespace Timetable.Data.Repositories;

public sealed class WorkloadRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    /// <summary>Навчальний план групи на семестр із підсумками розподілу.</summary>
    public Task<IReadOnlyList<CurriculumRow>> CurriculumAsync(int semesterId, int groupId, CancellationToken ct = default) =>
        QueryAsync<CurriculumRow>("""
            SELECT c.curriculum_item_id, ci.discipline_id, c.discipline, d.commission_id,
                   lt.code AS lesson_type_code, c.lesson_type, c.is_scheduled,
                   c.plan_hours, c.by_subgroups, c.teacher_hours_needed,
                   c.assigned_hours, c.unassigned_hours, c.scheduled_hours
            FROM v_curriculum_coverage c
            JOIN curriculum_item ci ON ci.id = c.curriculum_item_id
            JOIN discipline d       ON d.id = ci.discipline_id
            JOIN lesson_type lt     ON lt.id = ci.lesson_type_id
            WHERE c.semester_id = @semesterId AND c.group_id = @groupId
            ORDER BY c.discipline, lt.id
            """, new { semesterId, groupId }, ct);

    public Task<IReadOnlyList<AssignmentRow>> AssignmentsAsync(int semesterId, int groupId, CancellationToken ct = default) =>
        QueryAsync<AssignmentRow>("""
            SELECT workload_id, curriculum_item_id, semester_id, group_id, subgroup_no, teacher_id, teacher,
                   discipline, lesson_type_code, lesson_type, is_scheduled, hours, scheduled_hours, remaining_hours
            FROM v_workload_status
            WHERE semester_id = @semesterId AND group_id = @groupId
            ORDER BY discipline, lesson_type_code, subgroup_no NULLS FIRST, teacher
            """, new { semesterId, groupId }, ct);

    /// <summary>Викладачі, що працюють у семестрі, з розподіленими годинами навчального року.</summary>
    public Task<IReadOnlyList<TeacherOption>> TeacherOptionsAsync(int semesterId, CancellationToken ct = default) =>
        QueryAsync<TeacherOption>("""
            SELECT t.id, t.short_name, t.commission_id,
                   round(t.rate * p.hours_per_rate)::int AS norm_hours,
                   coalesce((SELECT sum(w.hours)
                             FROM workload_assignment w
                             JOIN semester s2 ON s2.id = w.semester_id
                             WHERE w.teacher_id = t.id AND s2.academic_year_id = s.academic_year_id), 0)::int AS assigned_hours
            FROM teacher t
            CROSS JOIN policy p
            JOIN semester s ON s.id = @semesterId
            WHERE t.hired_on <= s.ends_on
              AND (t.dismissed_on IS NULL OR t.dismissed_on >= s.starts_on)
            ORDER BY t.short_name
            """, new { semesterId }, ct);

    public Task<int> AssignAsync(int curriculumItemId, int? subgroupNo, int teacherId, int hours, CancellationToken ct = default) =>
        ScalarGuardedAsync<int>("""
            INSERT INTO workload_assignment (curriculum_item_id, subgroup_no, teacher_id, hours)
            VALUES (@curriculumItemId, @subgroupNo, @teacherId, @hours)
            RETURNING id
            """, new { curriculumItemId, subgroupNo, teacherId, hours }, ct);

    public Task<int> DeleteAsync(int workloadId, CancellationToken ct = default) =>
        ExecuteGuardedAsync("DELETE FROM workload_assignment WHERE id = @workloadId", new { workloadId }, ct);

    public Task<IReadOnlyList<TeacherLoadRow>> TeacherLoadsAsync(int academicYearId, int? commissionId, CancellationToken ct = default) =>
        QueryAsync<TeacherLoadRow>("""
            SELECT l.teacher_id, l.short_name, l.commission_id, c.name AS commission,
                   l.academic_year_id, l.academic_year, l.rate, l.norm_hours, l.hard_limit_hours,
                   l.assigned_hours, l.classroom_hours, l.other_hours, l.timetable_hours, l.conducted_hours,
                   l.load_pct, l.load_status
            FROM v_teacher_load l
            JOIN cycle_commission c ON c.id = l.commission_id
            WHERE l.academic_year_id = @academicYearId
              AND (@commissionId::int IS NULL OR l.commission_id = @commissionId)
            ORDER BY l.load_pct DESC, l.short_name
            """, new { academicYearId, commissionId }, ct);
}

public sealed class ScheduleRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    private const string SlotColumns = """
        slot_id, semester_id, day_of_week, day_name, pair_no, starts_at, ends_at, week_kind,
        group_id, group_code, subgroup_no, discipline, discipline_short, lesson_type_code, lesson_type,
        teacher_id, teacher, classroom_id, classroom
        """;

    /// <summary>Слоти семестру для групи / викладача / аудиторії.</summary>
    public Task<IReadOnlyList<SlotView>> GridAsync(int semesterId, GridMode mode, int entityId, CancellationToken ct = default)
    {
        // Ім'я колонки — лише з переліку режимів, тож підстановка безпечна; окремий запит на кожен
        // режим дозволяє планувальнику використати відповідний GiST-індекс обмеження EXCLUDE.
        var column = mode switch
        {
            GridMode.Teacher => "teacher_id",
            GridMode.Classroom => "classroom_id",
            _ => "group_id"
        };
        return QueryAsync<SlotView>($"""
            SELECT {SlotColumns}
            FROM v_timetable
            WHERE semester_id = @semesterId AND {column} = @entityId
            ORDER BY day_of_week, pair_no, weeks, subgroup_no NULLS FIRST
            """, new { semesterId, entityId }, ct);
    }

    public Task<IReadOnlyList<Lookup>> TeachersInSemesterAsync(int semesterId, CancellationToken ct = default) =>
        QueryAsync<Lookup>("""
            SELECT DISTINCT t.id, t.short_name AS name
            FROM schedule_slot s JOIN teacher t ON t.id = s.teacher_id
            WHERE s.semester_id = @semesterId
            ORDER BY name
            """, new { semesterId }, ct);

    public Task<IReadOnlyList<Lookup>> ClassroomsAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("""
            SELECT r.id, r.building::text || '-' || r.room_no || ' · ' || rt.name || ', ' || r.capacity || ' місць' AS name
            FROM classroom r JOIN room_type rt ON rt.id = r.room_type_id
            ORDER BY r.building, lpad(r.room_no, 5, '0')
            """, ct: ct);

    /// <summary>Аудиторне навантаження групи, яке ще не повністю стоїть у розкладі.</summary>
    public Task<IReadOnlyList<AssignmentRow>> OpenWorkloadAsync(int semesterId, int groupId, CancellationToken ct = default) =>
        QueryAsync<AssignmentRow>("""
            SELECT workload_id, curriculum_item_id, semester_id, group_id, subgroup_no, teacher_id, teacher,
                   discipline, lesson_type_code, lesson_type, is_scheduled, hours, scheduled_hours, remaining_hours
            FROM v_workload_status
            WHERE semester_id = @semesterId AND group_id = @groupId AND is_scheduled AND remaining_hours > 0
            ORDER BY discipline, lesson_type_code, subgroup_no NULLS FIRST
            """, new { semesterId, groupId }, ct);

    public Task<IReadOnlyList<FreeRoom>> FreeRoomsAsync(int workloadId, int day, int pair, WeekKind weeks, CancellationToken ct = default) =>
        QueryAsync<FreeRoom>("""
            SELECT classroom_id, label, room_type, capacity
            FROM fn_free_rooms_for(@workloadId, @day, @pair, @weeks::int4range)
            """, new { workloadId, day, pair, weeks = weeks.ToRange() }, ct);

    /// <summary>
    /// Ставить заняття в розклад. Конфлікти відхиляють обмеження EXCLUDE (23P01) і тригери —
    /// тоді в тій самій транзакції (після відкату до SAVEPOINT) знаходимо, з чим саме конфлікт.
    /// </summary>
    public async Task<SlotResult> AddSlotAsync(NewSlot slot, CancellationToken ct = default)
    {
        try
        {
            var id = await ScalarGuardedAsync<int>("""
                INSERT INTO schedule_slot (workload_id, day_of_week, pair_no, weeks, classroom_id)
                VALUES (@WorkloadId, @DayOfWeek, @PairNo, @weeks::int4range, @ClassroomId)
                RETURNING id
                """, new { slot.WorkloadId, slot.DayOfWeek, slot.PairNo, weeks = slot.Weeks.ToRange(), slot.ClassroomId }, ct);
            return SlotResult.Ok(id);
        }
        catch (DbRuleException e) when (e.IsScheduleConflict)
        {
            var conflicts = await ConflictsAsync(slot, ct);
            return SlotResult.Fail(e, conflicts);
        }
        catch (DbRuleException e)
        {
            return SlotResult.Fail(e, []);
        }
    }

    public Task<IReadOnlyList<SlotConflict>> ConflictsAsync(NewSlot slot, CancellationToken ct = default) =>
        QueryAsync<SlotConflict>("""
            SELECT slot_id, reasons, group_code, subgroup_no, discipline, lesson_type, teacher, classroom, week_kind
            FROM fn_slot_conflicts(@WorkloadId, @DayOfWeek, @PairNo, @weeks::int4range, @ClassroomId)
            """, new { slot.WorkloadId, slot.DayOfWeek, slot.PairNo, weeks = slot.Weeks.ToRange(), slot.ClassroomId }, ct);

    /// <summary>
    /// Видаляє слот разом із ЗАПЛАНОВАНИМИ заняттями журналу. Якщо є історія (проведені,
    /// скасовані, заміни), FK fk_occurrence_slot не дасть видалити — історія захищена.
    /// </summary>
    public Task<int> DeleteSlotAsync(int slotId, CancellationToken ct = default) =>
        GuardedAsync(async exec =>
        {
            await exec("DELETE FROM lesson_occurrence WHERE slot_id = @slotId AND status = 'planned'", new { slotId });
            return await exec("DELETE FROM schedule_slot WHERE id = @slotId", new { slotId });
        }, ct);

    /// <summary>Генерує заплановані заняття журналу для нових слотів семестру.</summary>
    public Task<long> GenerateOccurrencesAsync(int semesterId, CancellationToken ct = default) =>
        ScalarGuardedAsync<long>("SELECT fn_generate_occurrences(@semesterId)", new { semesterId }, ct);
}

public sealed class SlotResult
{
    public bool Success { get; private init; }
    public int? SlotId { get; private init; }
    public DbRuleException? Error { get; private init; }
    public IReadOnlyList<SlotConflict> Conflicts { get; private init; } = [];

    public static SlotResult Ok(int id) => new() { Success = true, SlotId = id };

    public static SlotResult Fail(DbRuleException error, IReadOnlyList<SlotConflict> conflicts) =>
        new() { Success = false, Error = error, Conflicts = conflicts };
}

public sealed class PerfRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    /// <summary>Схема perf з'являється після першого запуску perf/run.sh.</summary>
    public Task<bool> IsAvailableAsync(CancellationToken ct = default) =>
        ScalarAsync<bool>("SELECT to_regclass('perf.run') IS NOT NULL AND has_schema_privilege('perf', 'USAGE')", ct: ct);

    public Task<IReadOnlyList<PerfRun>> RunsAsync(CancellationToken ct = default) =>
        QueryAsync<PerfRun>("""
            SELECT id, started_at, label, runs, settings::text AS settings, data_volume::text AS data_volume
            FROM perf.run
            ORDER BY id DESC
            """, ct: ct);

    public Task<IReadOnlyList<PerfVariant>> SummaryAsync(long runId, CancellationToken ct = default) =>
        QueryAsync<PerfVariant>("""
            SELECT v.query_code, v.variant, v.median_ms, v.min_ms, v.max_ms, v.cold_ms, v.planning_ms,
                   v.shared_hit, v.cold_shared_read, v.temp_written, v.actual_rows, v.top_node,
                   (SELECT string_agg(a.object_name || ' (' || pg_size_pretty(a.size_bytes) || ')', ', ')
                    FROM perf.artifact a
                    WHERE a.run_id = v.run_id AND a.query_code = v.query_code AND a.variant = v.variant) AS objects
            FROM perf.v_summary v
            WHERE v.run_id = @runId
            ORDER BY v.query_code, v.variant
            """, new { runId }, ct);

    /// <summary>Підсумки знімків pg_stat_statements застосунку (якщо їх уже робили perf/app_snapshot.sh).</summary>
    public async Task<IReadOnlyList<PlanCacheSnapshot>> PlanCacheAsync(CancellationToken ct = default) =>
        await ScalarAsync<bool>("SELECT to_regclass('perf.statement_snapshot') IS NOT NULL", ct: ct)
            ? await QueryAsync<PlanCacheSnapshot>("""
                SELECT label, max(taken_at) AS taken_at, sum(calls)::bigint AS calls, sum(plans)::bigint AS plans,
                       round(sum(total_plan_ms), 1) AS plan_ms, round(sum(total_exec_ms), 1) AS exec_ms
                FROM perf.statement_snapshot
                GROUP BY label
                ORDER BY label
                """, ct: ct)
            : [];

    /// <summary>План «теплого» запуску, найближчого до медіани (EXPLAIN … FORMAT JSON).</summary>
    public Task<string?> PlanAsync(long runId, string queryCode, string variant, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<string>("""
            WITH m AS (
                SELECT plan, (plan -> 0 ->> 'Execution Time')::numeric AS t
                FROM perf.measurement
                WHERE run_id = @runId AND query_code = @queryCode AND variant = @variant AND cache = 'warm'
            )
            SELECT plan::text
            FROM m
            ORDER BY abs(t - (SELECT percentile_cont(0.5) WITHIN GROUP (ORDER BY t) FROM m)::numeric)
            LIMIT 1
            """, new { runId, queryCode, variant }, ct);
}

public sealed class DashboardRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    public Task<DashboardStats?> StatsAsync(int semesterId, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<DashboardStats>("""
            WITH sem AS (
                SELECT s.id, s.academic_year_id, y.name || ', ' || s.term || '-й семестр' AS label
                FROM semester s JOIN academic_year y ON y.id = s.academic_year_id
                WHERE s.id = @semesterId
            ), lessons AS (
                SELECT count(*)                                         AS total,
                       count(*) FILTER (WHERE o.status = 'conducted')   AS conducted,
                       count(*) FILTER (WHERE o.status = 'replaced')    AS replaced,
                       count(*) FILTER (WHERE o.status = 'cancelled')   AS cancelled
                FROM lesson_occurrence o
                JOIN schedule_slot sl ON sl.id = o.slot_id
                WHERE sl.semester_id = @semesterId
            ), year_load AS (
                SELECT w.teacher_id, sum(w.hours) AS hours
                FROM workload_assignment w
                JOIN semester s2 ON s2.id = w.semester_id
                WHERE s2.academic_year_id = (SELECT academic_year_id FROM sem)
                GROUP BY w.teacher_id
            )
            SELECT (SELECT label FROM sem)                                                     AS semester_label,
                   (SELECT count(*) FROM v_group_year gy
                    WHERE gy.academic_year_id = (SELECT academic_year_id FROM sem))::int        AS groups,
                   (SELECT count(*) FROM teacher WHERE dismissed_on IS NULL)::int               AS active_teachers,
                   (SELECT count(*) FROM classroom)::int                                       AS classrooms,
                   (SELECT count(*) FROM schedule_slot WHERE semester_id = @semesterId)::int   AS slots,
                   l.total AS lessons_total, l.conducted AS lessons_conducted,
                   l.replaced AS lessons_replaced, l.cancelled AS lessons_cancelled,
                   (SELECT count(*) FROM year_load yl JOIN teacher t ON t.id = yl.teacher_id CROSS JOIN policy p
                    WHERE yl.hours > t.rate * p.hours_per_rate)::int                           AS teachers_over_norm,
                   (SELECT count(*) FROM curriculum_item ci
                    WHERE ci.semester_id = @semesterId
                      AND ci.hours * CASE WHEN ci.by_subgroups THEN 2 ELSE 1 END >
                          coalesce((SELECT sum(w.hours) FROM workload_assignment w
                                    WHERE w.curriculum_item_id = ci.id), 0))::int               AS unassigned_items
            FROM lessons l
            """, new { semesterId }, ct);

    // Заняття дати: слоти семестру на цей день тижня (≈ 740 на великих даних) і пошук кожного
    // заняття за uq_occurrence (slot_id, lesson_date) — без перегляду 1,4 млн рядків журналу (~10 мс).
    private const string TodayLessons = """
        FROM schedule_slot sl
        JOIN lesson_occurrence o ON o.slot_id = sl.id AND o.lesson_date = @today
        WHERE sl.semester_id = @semesterId AND sl.day_of_week = @dayOfWeek
        """;

    private static int IsoDayOfWeek(DateOnly date) => date.DayOfWeek == DayOfWeek.Sunday ? 7 : (int)date.DayOfWeek;

    /// <summary>Заняття сьогодні за парами дзвінків (усі пари, навіть без занять).</summary>
    public Task<IReadOnlyList<PairLoadRow>> TodayByPairAsync(int semesterId, DateOnly today, CancellationToken ct = default) =>
        QueryAsync<PairLoadRow>($"""
            SELECT ps.pair_no, ps.starts_at, ps.ends_at,
                   coalesce(d.total, 0) AS total, coalesce(d.conducted, 0) AS conducted,
                   coalesce(d.replaced, 0) AS replaced, coalesce(d.cancelled, 0) AS cancelled
            FROM pair_slot ps
            LEFT JOIN (
                SELECT sl.pair_no,
                       count(*)::int                                     AS total,
                       count(*) FILTER (WHERE o.status = 'conducted')::int AS conducted,
                       count(*) FILTER (WHERE o.status = 'replaced')::int  AS replaced,
                       count(*) FILTER (WHERE o.status = 'cancelled')::int AS cancelled
                {TodayLessons}
                GROUP BY sl.pair_no
            ) d ON d.pair_no = ps.pair_no
            ORDER BY ps.pair_no
            """, new { semesterId, today, dayOfWeek = IsoDayOfWeek(today) }, ct);

    /// <summary>
    /// Скасування й заміни сьогодні. Спершу заняття дати (як у TodayByPairAsync), потім рядок розкладу
    /// кожного через LATERAL (… OFFSET 0): v_timetable читається за первинними ключами (~17 мс).
    /// </summary>
    public Task<IReadOnlyList<LessonView>> TodayEventsAsync(int semesterId, DateOnly today, int limit, CancellationToken ct = default) =>
        QueryAsync<LessonView>("""
            SELECT o.id, o.lesson_date, o.status::text AS status, fn_status_name(o.status) AS status_name, t.slot_id,
                   t.semester_id, t.day_of_week, t.pair_no, t.starts_at, t.ends_at, t.week_kind, t.group_id,
                   t.group_code, t.subgroup_no, t.discipline, t.discipline_short, t.lesson_type_code, t.lesson_type,
                   t.teacher_id, t.teacher, o.substitute_teacher_id, st.short_name AS substitute, t.classroom_id,
                   t.classroom, o.cancel_reason
            FROM schedule_slot sl
            JOIN lesson_occurrence o ON o.slot_id = sl.id AND o.lesson_date = @today
            LEFT JOIN teacher st ON st.id = o.substitute_teacher_id
            CROSS JOIN LATERAL (SELECT * FROM v_timetable vt WHERE vt.slot_id = o.slot_id OFFSET 0) t
            WHERE sl.semester_id = @semesterId AND sl.day_of_week = @dayOfWeek
              AND o.status IN ('cancelled', 'replaced')
            ORDER BY t.pair_no, t.group_code
            LIMIT @limit
            """, new { semesterId, today, dayOfWeek = IsoDayOfWeek(today), limit }, ct);

    /// <summary>
    /// Скільки різних аудиторій зайнято в кожній клітинці розкладу (день × пара) за семестр — для теплової
    /// карти. Слоти чисельника й знаменника рахуються разом: аудиторія зайнята хоча б через тиждень.
    /// </summary>
    public Task<IReadOnlyList<RoomHeatCell>> RoomHeatAsync(int semesterId, CancellationToken ct = default) =>
        QueryAsync<RoomHeatCell>("""
            SELECT sl.day_of_week, sl.pair_no, count(DISTINCT sl.classroom_id)::int AS busy
            FROM schedule_slot sl
            WHERE sl.semester_id = @semesterId
            GROUP BY sl.day_of_week, sl.pair_no
            """, new { semesterId }, ct);

    /// <summary>Межі семестру й кількість тижнів.</summary>
    public Task<SemesterProgressRow?> ProgressAsync(int semesterId, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<SemesterProgressRow>("""
            SELECT s.starts_on, s.ends_on,
                   count(w.week_no)::int                         AS weeks_total,
                   count(w.week_no) FILTER (WHERE w.is_teaching)::int AS teaching_weeks
            FROM semester s
            LEFT JOIN study_week w ON w.semester_id = s.id
            WHERE s.id = @semesterId
            GROUP BY s.id
            """, new { semesterId }, ct);

    /// <summary>Лічильники бічного меню: події дня, нерозподілені рядки плану, викладачі понад норму (~10 мс).</summary>
    public Task<NavCounters?> CountersAsync(int semesterId, DateOnly today, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<NavCounters>($"""
            SELECT (SELECT count(*) {TodayLessons} AND o.status IN ('cancelled', 'replaced'))::int AS today_events,
                   (SELECT count(*) FROM curriculum_item ci
                    WHERE ci.semester_id = @semesterId
                      AND ci.hours * CASE WHEN ci.by_subgroups THEN 2 ELSE 1 END >
                          coalesce((SELECT sum(w.hours) FROM workload_assignment w
                                    WHERE w.curriculum_item_id = ci.id), 0))::int AS unassigned_items,
                   (SELECT count(*)
                    FROM (SELECT w.teacher_id, sum(w.hours) AS hours
                          FROM workload_assignment w
                          JOIN semester s ON s.id = w.semester_id
                          WHERE s.academic_year_id = (SELECT academic_year_id FROM semester WHERE id = @semesterId)
                          GROUP BY w.teacher_id) y
                    JOIN teacher t ON t.id = y.teacher_id
                    CROSS JOIN policy p
                    WHERE y.hours > t.rate * p.hours_per_rate)::int AS teachers_over_norm
            """, new { semesterId, today, dayOfWeek = IsoDayOfWeek(today) }, ct);
}
