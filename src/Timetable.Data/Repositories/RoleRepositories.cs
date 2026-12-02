using Timetable.Domain;

namespace Timetable.Data.Repositories;

/// <summary>Стовпці представлення v_lesson для <see cref="LessonView"/>.</summary>
internal static class LessonSql
{
    public const string Columns = """
        l.id, l.lesson_date, l.status::text AS status, l.status_name, l.slot_id, l.semester_id, l.day_of_week,
        l.pair_no, l.starts_at, l.ends_at, l.week_kind, l.group_id, l.group_code, l.subgroup_no, l.discipline,
        l.discipline_short, l.lesson_type_code, l.lesson_type, l.teacher_id, l.teacher, l.substitute_teacher_id,
        l.substitute, l.classroom_id, l.classroom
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

    public Task<IReadOnlyList<LessonView>> GroupDayAsync(DateOnly date, int groupId, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            {WithNote}
            WHERE l.lesson_date = @date AND l.group_id = @groupId
            ORDER BY l.pair_no, l.subgroup_no NULLS FIRST
            """, new { date, groupId }, ct);

    /// <summary>Заняття викладача за день: власні пари й заміни (UNION ALL — кожна гілка йде своїм індексом).</summary>
    public Task<IReadOnlyList<LessonView>> TeacherDayAsync(DateOnly date, int teacherId, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            SELECT * FROM (
                {WithNote} WHERE l.lesson_date = @date AND l.teacher_id = @teacherId
                UNION ALL
                {WithNote} WHERE l.lesson_date = @date AND l.substitute_teacher_id = @teacherId
            ) x
            ORDER BY pair_no, group_code
            """, new { date, teacherId }, ct);

    public Task<LessonView?> GetAsync(long id, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<LessonView>($"{WithNote} WHERE l.id = @id", new { id }, ct);

    public Task<IReadOnlyList<SubstituteCandidate>> CandidatesAsync(long occurrenceId, CancellationToken ct = default) =>
        QueryAsync<SubstituteCandidate>(
            "SELECT teacher_id, short_name, same_commission FROM fn_substitute_candidates(@occurrenceId)",
            new { occurrenceId }, ct);

    /// <summary>Новий статус заняття. Правила (дата, звільнення, зайнятість замінювача) — у тригері БД.</summary>
    public Task<int> SetStatusAsync(long id, string status, int? substituteTeacherId, CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            UPDATE lesson_occurrence
            SET status = @status::lesson_status, substitute_teacher_id = @substituteTeacherId
            WHERE id = @id
            """, new { id, status, substituteTeacherId }, ct);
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

    /// <summary>Власні заняття й заміни за тиждень.</summary>
    public Task<IReadOnlyList<LessonView>> WeekAsync(DateOnly from, DateOnly to, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            SELECT * FROM (
                SELECT {LessonSql.Columns} FROM v_lesson l
                WHERE l.teacher_id = (SELECT fn_app_teacher_id()) AND l.lesson_date BETWEEN @from AND @to
                UNION ALL
                SELECT {LessonSql.Columns} FROM v_lesson l
                WHERE l.substitute_teacher_id = (SELECT fn_app_teacher_id()) AND l.lesson_date BETWEEN @from AND @to
            ) x
            ORDER BY lesson_date, pair_no
            """, new { from, to }, ct);

    /// <summary>
    /// Статус власного заняття. Політика RLS пропускає лише власні заняття (чуже → 0 рядків)
    /// і лише «проведено» / «скасовано» (інакше 42501).
    /// </summary>
    public Task<int> SetOwnStatusAsync(long id, string status, CancellationToken ct = default) =>
        ExecuteGuardedAsync("UPDATE lesson_occurrence SET status = @status::lesson_status WHERE id = @id",
                            new { id, status }, ct);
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

    public Task<IReadOnlyList<LessonView>> WeekAsync(DateOnly from, DateOnly to, CancellationToken ct = default) =>
        QueryAsync<LessonView>($"""
            SELECT {LessonSql.Columns}
            FROM v_lesson l
            WHERE l.group_id = (SELECT fn_app_group_id()) AND l.lesson_date BETWEEN @from AND @to
            ORDER BY l.lesson_date, l.pair_no, l.subgroup_no NULLS FIRST
            """, new { from, to }, ct);

    public Task<IReadOnlyList<GroupDisciplineRow>> DisciplinesAsync(int semesterId, CancellationToken ct = default) =>
        QueryAsync<GroupDisciplineRow>("""
            SELECT discipline, lesson_type_id, lesson_type_code, lesson_type, subgroup_no, teacher, teacher_full_name
            FROM v_group_discipline
            WHERE group_id = (SELECT fn_app_group_id()) AND semester_id = @semesterId
            ORDER BY discipline, lesson_type_id, subgroup_no NULLS FIRST
            """, new { semesterId }, ct);
}
