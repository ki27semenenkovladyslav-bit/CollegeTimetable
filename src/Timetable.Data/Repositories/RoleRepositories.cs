using Timetable.Domain;

namespace Timetable.Data.Repositories;

/// <summary>
/// SQL занять журналу для <see cref="LessonView"/>. Форма запитів — за результатами лабораторії
/// (perf/queries/q8_teacher_week): v_lesson об'єднує 14 таблиць — більше за from_collapse_limit = 8,
/// тому вкладене v_timetable планується окремо від вибіркових умов зовнішнього запиту.
/// </summary>
internal static class LessonSql
{
    public const string Columns = """
        l.id, l.lesson_date, l.status::text AS status, l.status_name, l.slot_id, l.semester_id, l.day_of_week,
        l.pair_no, l.starts_at, l.ends_at, l.week_kind, l.group_id, l.group_code, l.subgroup_no, l.discipline,
        l.discipline_short, l.lesson_type_code, l.lesson_type, l.teacher_id, l.teacher, l.substitute_teacher_id,
        l.substitute, l.classroom_id, l.classroom, l.cancel_reason
        """;

    /// <summary>
    /// Заміни, які проводить викладач <paramref name="substitute"/> за період @from…@to: спершу заняття
    /// за частковим індексом ix_occurrence_substitute, потім рядок розкладу кожного через
    /// LATERAL (… OFFSET 0) — «бар'єр» не дає злити підзапит, тож v_timetable читається за первинними
    /// ключами, а не будується для всіх слотів (у лабораторії: 123 мс → 1,8 мс).
    /// Стовпці — у тому самому порядку, що й <see cref="Columns"/>.
    /// </summary>
    /// <param name="substitute">SQL-вираз викладача — лише константи цього класу викликачів
    /// (<c>@teacherId</c> або <c>(SELECT fn_app_teacher_id())</c>), не дані користувача.</param>
    /// <param name="extraColumns">Додаткові стовпці (напр. <c>, o.note</c> у журналі диспетчера).</param>
    /// <remarks>Заміна завжди має статус replaced (ck_occurrence_substitute), а причина скасування буває
    /// лише в cancelled (ck_occurrence_cancel_reason) — тому NULL, без читання колонки, закритої для
    /// публічних ролей (її показує лише v_lesson).</remarks>
    public static string Substitutions(string substitute, string extraColumns = "") => $"""
        SELECT o.id, o.lesson_date, o.status::text AS status, fn_status_name(o.status) AS status_name, t.slot_id,
               t.semester_id, t.day_of_week, t.pair_no, t.starts_at, t.ends_at, t.week_kind, t.group_id,
               t.group_code, t.subgroup_no, t.discipline, t.discipline_short, t.lesson_type_code, t.lesson_type,
               t.teacher_id, t.teacher, o.substitute_teacher_id, st.short_name AS substitute, t.classroom_id,
               t.classroom, NULL::text AS cancel_reason{extraColumns}
        FROM lesson_occurrence o
        JOIN teacher st ON st.id = o.substitute_teacher_id
        CROSS JOIN LATERAL (SELECT * FROM v_timetable vt WHERE vt.slot_id = o.slot_id OFFSET 0) t
        WHERE o.substitute_teacher_id = {substitute} AND o.lesson_date BETWEEN @from AND @to
        """;
}

/// <summary>Облікові записи застосунку (сторінка «Користувачі» — лише адміністратор).</summary>
public sealed class UserRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    /// <summary>Перевірка пароля відбувається в БД (bcrypt, fn_app_login).</summary>
    public Task<AppUserRow?> LoginAsync(string login, string password, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<AppUserRow>(
            "SELECT id, login, display_name, role, teacher_id, group_id FROM fn_app_login(@login, @password)",
            new { login, password }, ct);

    private const string AccountSelect = """
        SELECT u.id, u.login, u.display_name, u.role::text AS role, u.teacher_id, t.short_name AS teacher,
               u.group_id,
               (SELECT gy.group_code
                FROM v_group_year gy
                JOIN academic_year y ON y.id = gy.academic_year_id
                WHERE gy.group_id = u.group_id
                ORDER BY (current_date BETWEEN y.starts_on AND y.ends_on) DESC, y.start_year DESC
                LIMIT 1) AS group_code,
               u.is_active, u.created_at, u.last_login_at
        FROM app_user u
        LEFT JOIN teacher t ON t.id = u.teacher_id
        """;

    public Task<IReadOnlyList<AccountRow>> ListAsync(CancellationToken ct = default) =>
        QueryAsync<AccountRow>($"{AccountSelect} ORDER BY u.role DESC, u.login", ct: ct);

    public Task<AccountRow?> GetAsync(int id, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<AccountRow>($"{AccountSelect} WHERE u.id = @id", new { id }, ct);

    /// <summary>Новий обліковий запис: хеш пароля обчислює БД (fn_app_create_user).</summary>
    public Task<int> CreateAsync(AccountInput a, CancellationToken ct = default) =>
        ScalarGuardedAsync<int>("""
            SELECT fn_app_create_user(@Login, @DisplayName, @role::app_role, @Password, @TeacherId, @GroupId)
            """, new { a.Login, a.DisplayName, role = a.Role.ToCode(), a.Password, a.TeacherId, a.GroupId }, ct);

    /// <summary>Роль, прив'язка, ім'я: прямий UPDATE (колонкові права tt_admin; правила — CHECK і тригери).</summary>
    public Task<int> UpdateAsync(int id, AccountInput a, CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            UPDATE app_user
            SET display_name = coalesce(nullif(btrim(@DisplayName), ''),
                                        fn_app_default_name(@role::app_role, @TeacherId, @GroupId), login),
                role = @role::app_role, teacher_id = @TeacherId, group_id = @GroupId
            WHERE id = @id
            """, new { id, a.DisplayName, role = a.Role.ToCode(), a.TeacherId, a.GroupId }, ct);

    public Task<int> SetActiveAsync(int id, bool active, CancellationToken ct = default) =>
        ExecuteGuardedAsync("UPDATE app_user SET is_active = @active WHERE id = @id", new { id, active }, ct);

    public Task<int> SetPasswordAsync(int id, string password, CancellationToken ct = default) =>
        ExecuteGuardedAsync("SELECT fn_app_set_password(@id, @password)", new { id, password }, ct);

    /// <summary>Працюючі викладачі; ті, хто вже має обліковий запис, позначені логіном.</summary>
    public Task<IReadOnlyList<Lookup>> TeacherOptionsAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("""
            SELECT t.id, t.short_name || coalesce(' · вже є запис ' || u.login, '') AS name
            FROM teacher t
            LEFT JOIN app_user u ON u.teacher_id = t.id
            WHERE t.dismissed_on IS NULL OR t.dismissed_on >= current_date
            ORDER BY t.short_name, t.id
            """, ct: ct);

    /// <summary>Групи, що навчаються в поточному навчальному році (шифр на цей рік).</summary>
    public Task<IReadOnlyList<Lookup>> GroupOptionsAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("""
            SELECT gy.group_id AS id, gy.group_code || ' · ' || gy.specialty AS name
            FROM v_group_year gy
            JOIN academic_year y ON y.id = gy.academic_year_id
            WHERE current_date BETWEEN y.starts_on AND y.ends_on
            ORDER BY gy.course_no, gy.specialty_code, gy.group_code
            """, ct: ct);
}

/// <summary>Журнал занять диспетчера: статуси, скасування, заміни (RLS: усі рядки).</summary>
public sealed class JournalRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    private const string WithNote = $"""
        SELECT {LessonSql.Columns}, o.note
        FROM v_lesson l
        JOIN lesson_occurrence o ON o.id = l.id
        """;

    /// <summary>
    /// Заняття групи за день. Предикат semester_id (семестр дати знає застосунок) обмежує слоти групи
    /// одним семестром — без нього обходяться слоти всіх років навчання групи.
    /// </summary>
    public Task<IReadOnlyList<LessonView>> GroupDayAsync(DateOnly date, int groupId, int semesterId, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            {WithNote}
            WHERE l.lesson_date = @date AND l.group_id = @groupId AND l.semester_id = @semesterId
            ORDER BY l.pair_no, l.subgroup_no NULLS FIRST
            """, new { date, groupId, semesterId }, ct);

    /// <summary>Заняття викладача за день: власні пари (слоти семестру) і заміни — кожна гілка своїм індексом.</summary>
    public Task<IReadOnlyList<LessonView>> TeacherDayAsync(DateOnly date, int teacherId, int semesterId, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            SELECT * FROM (
                {WithNote}
                WHERE l.lesson_date = @date AND l.teacher_id = @teacherId AND l.semester_id = @semesterId
                UNION ALL
                {LessonSql.Substitutions("@teacherId", ", o.note")}
            ) x
            ORDER BY pair_no, group_code
            """, new { date, from = date, to = date, teacherId, semesterId }, ct);

    public Task<IReadOnlyList<SubstituteCandidate>> CandidatesAsync(long occurrenceId, CancellationToken ct = default) =>
        QueryAsync<SubstituteCandidate>(
            "SELECT teacher_id, short_name, same_commission FROM fn_substitute_candidates(@occurrenceId)",
            new { occurrenceId }, ct);

    /// <summary>
    /// Новий статус заняття. Правила (дата, звільнення, зайнятість замінювача) — у тригері БД;
    /// причина скасування — лише для статусу cancelled (CHECK ck_occurrence_cancel_reason).
    /// </summary>
    public Task<int> SetStatusAsync(long id, string status, int? substituteTeacherId, string? cancelReason,
                                    CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            UPDATE lesson_occurrence
            SET status = @status::lesson_status, substitute_teacher_id = @substituteTeacherId,
                cancel_reason = @cancelReason
            WHERE id = @id
            """, new { id, status, substituteTeacherId, cancelReason }, ct);
}

/// <summary>
/// Кабінет викладача. Ідентичність — лише з БД (fn_app_teacher_id() за timetable.app_user):
/// жоден запит не приймає id викладача від клієнта.
/// </summary>
public sealed class CabinetRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    public Task<TeacherInfo?> MeAsync(CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<TeacherInfo>("""
            SELECT t.id, t.full_name, t.short_name, c.name AS commission
            FROM teacher t
            JOIN cycle_commission c ON c.id = t.commission_id
            WHERE t.id = fn_app_teacher_id()
            """, ct: ct);

    public Task<IReadOnlyList<MyLoadRow>> LoadAsync(CancellationToken ct = default) =>
        QueryAsync<MyLoadRow>("""
            SELECT teacher_id, academic_year_id, academic_year, rate, norm_hours, hard_limit_hours,
                   assigned_hours, classroom_hours, other_hours, timetable_hours, conducted_hours,
                   substitution_hours, load_pct, load_status
            FROM v_my_load
            ORDER BY academic_year_id DESC
            """, ct: ct);

    public Task<IReadOnlyList<MyWorkloadRow>> WorkloadAsync(int academicYearId, CancellationToken ct = default) =>
        QueryAsync<MyWorkloadRow>("""
            SELECT workload_id, semester_id, academic_year_id, term, group_id, group_code, subgroup_no, discipline,
                   lesson_type_code, lesson_type, is_scheduled, hours, scheduled_hours, conducted_hours
            FROM v_my_workload
            WHERE academic_year_id = @academicYearId
            ORDER BY term, discipline, group_code, lesson_type_code, subgroup_no NULLS FIRST
            """, new { academicYearId }, ct);

    /// <summary>
    /// Власні заняття (слоти семестру тижня) і заміни за тиждень — запит із лабораторії
    /// (perf/queries/q8_teacher_week/03_semester_lateral_fence.sql).
    /// </summary>
    public Task<IReadOnlyList<LessonView>> WeekAsync(DateOnly from, DateOnly to, int semesterId, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            SELECT * FROM (
                SELECT {LessonSql.Columns} FROM v_lesson l
                WHERE l.teacher_id = (SELECT fn_app_teacher_id()) AND l.semester_id = @semesterId
                  AND l.lesson_date BETWEEN @from AND @to
                UNION ALL
                {LessonSql.Substitutions("(SELECT fn_app_teacher_id())")}
            ) x
            ORDER BY lesson_date, pair_no
            """, new { from, to, semesterId }, ct);

    /// <summary>Найраніша дата заняття, статус якого ще можна змінити (вікно журналу; null — без обмеження).</summary>
    public Task<DateOnly?> EditFromAsync(CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<DateOnly?>("SELECT fn_journal_edit_from()", ct: ct);

    /// <summary>
    /// Статус власного заняття. Політика RLS пропускає лише власні заняття (чуже → 0 рядків)
    /// і лише «проведено» / «скасовано» (інакше 42501).
    /// </summary>
    public Task<int> SetOwnStatusAsync(long id, string status, string? cancelReason, CancellationToken ct = default) =>
        ExecuteGuardedAsync(
            "UPDATE lesson_occurrence SET status = @status::lesson_status, cancel_reason = @cancelReason WHERE id = @id",
            new { id, status, cancelReason }, ct);
}

/// <summary>Сторінка студента: група — лише з БД (fn_app_group_id()), усе лише для читання.</summary>
public sealed class StudentRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    public Task<StudentGroupInfo?> MyGroupAsync(DateOnly date, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<StudentGroupInfo>("""
            SELECT gy.group_id, gy.group_code, gy.course_no, gy.specialty_code, gy.specialty
            FROM v_group_year gy
            JOIN academic_year y ON y.id = gy.academic_year_id
            WHERE gy.group_id = fn_app_group_id()
            ORDER BY (@date BETWEEN y.starts_on AND y.ends_on) DESC, y.start_year DESC
            LIMIT 1
            """, new { date }, ct);

    /// <summary>Заняття групи за тиждень; semester_id обмежує слоти групи семестром тижня (×3,5 за замірами).</summary>
    public Task<IReadOnlyList<LessonView>> WeekAsync(DateOnly from, DateOnly to, int semesterId, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            SELECT {LessonSql.Columns}
            FROM v_lesson l
            WHERE l.group_id = (SELECT fn_app_group_id()) AND l.semester_id = @semesterId
              AND l.lesson_date BETWEEN @from AND @to
            ORDER BY l.lesson_date, l.pair_no, l.subgroup_no NULLS FIRST
            """, new { from, to, semesterId }, ct);

    public Task<IReadOnlyList<GroupDisciplineRow>> DisciplinesAsync(int semesterId, CancellationToken ct = default) =>
        QueryAsync<GroupDisciplineRow>("""
            SELECT discipline, lesson_type_id, lesson_type_code, lesson_type, subgroup_no, teacher_id, teacher, teacher_full_name
            FROM v_group_discipline
            WHERE group_id = (SELECT fn_app_group_id()) AND semester_id = @semesterId
            ORDER BY discipline, lesson_type_id, subgroup_no NULLS FIRST
            """, new { semesterId }, ct);
}

/// <summary>«Історія змін» (адміністратор): аудит change_log через v_change_log, keyset-пагінація за id.</summary>
public sealed class HistoryRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    /// <summary>
    /// Сторінка історії, новіші — першими. Keyset (id &lt; @before) замість OFFSET: зворотне читання
    /// первинного ключа зупиняється після @limit рядків, скільки б записів не було раніше (perf: Q4).
    /// </summary>
    public Task<IReadOnlyList<ChangeLogRow>> PageAsync(ChangeLogFilter f, long? before, int limit, CancellationToken ct = default) =>
        QueryAsync<ChangeLogRow>("""
            SELECT id, changed_at, db_user, app_user, table_name, table_title, operation, operation_name,
                   row_id, subject, details
            FROM v_change_log
            WHERE (@Table::text IS NULL OR table_name = @Table)
              AND (@Operation::text IS NULL OR operation = @Operation)
              AND (@User::text IS NULL OR app_user = @User)
              AND (NOT @AppOnly OR app_user IS NOT NULL)
              AND (@before::bigint IS NULL OR id < @before)
            ORDER BY id DESC
            LIMIT @limit
            """, new { f.Table, f.Operation, f.User, f.AppOnly, before, limit }, ct);

    public Task<IReadOnlyList<string>> UsersAsync(CancellationToken ct = default) =>
        QueryAsync<string>("SELECT DISTINCT app_user FROM change_log WHERE app_user IS NOT NULL ORDER BY 1", ct: ct);
}
