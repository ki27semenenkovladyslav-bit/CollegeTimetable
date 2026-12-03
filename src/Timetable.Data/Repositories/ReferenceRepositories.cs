using Timetable.Domain;

namespace Timetable.Data.Repositories;

public sealed class CalendarRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    public Task<IReadOnlyList<SemesterRow>> GetSemestersAsync(CancellationToken ct = default) =>
        QueryAsync<SemesterRow>("""
            SELECT s.id, s.academic_year_id, y.name AS academic_year, y.start_year, s.term, s.starts_on, s.ends_on
            FROM semester s
            JOIN academic_year y ON y.id = s.academic_year_id
            ORDER BY s.starts_on DESC
            """, ct: ct);

    /// <summary>Семестр, що триває зараз, або найближчий до сьогоднішньої дати.</summary>
    public Task<int?> GetCurrentSemesterIdAsync(CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<int?>("""
            SELECT id FROM semester
            ORDER BY (current_date BETWEEN starts_on AND ends_on) DESC, abs(current_date - starts_on)
            LIMIT 1
            """, ct: ct);

    public Task<IReadOnlyList<AcademicYearRow>> GetAcademicYearsAsync(CancellationToken ct = default) =>
        QueryAsync<AcademicYearRow>("SELECT id, start_year, name FROM academic_year ORDER BY start_year DESC", ct: ct);

    public Task<int?> GetCurrentAcademicYearIdAsync(CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<int?>("""
            SELECT id FROM academic_year
            ORDER BY (current_date BETWEEN starts_on AND ends_on) DESC, start_year DESC
            LIMIT 1
            """, ct: ct);

    public Task<IReadOnlyList<PairSlotRow>> GetPairsAsync(CancellationToken ct = default) =>
        QueryAsync<PairSlotRow>("SELECT pair_no, starts_at, ends_at FROM pair_slot ORDER BY pair_no", ct: ct);

    /// <summary>Семестр, що містить дату, або найближчий до неї.</summary>
    public Task<int?> GetSemesterIdForDateAsync(DateOnly date, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<int?>("""
            SELECT id FROM semester
            ORDER BY (@date BETWEEN starts_on AND ends_on) DESC, abs(@date - starts_on)
            LIMIT 1
            """, new { date }, ct);

    /// <summary>Навчальний тиждень (номер, чисельник / знаменник), на який припадає дата.</summary>
    public Task<StudyWeekInfo?> GetWeekAsync(DateOnly date, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<StudyWeekInfo>("""
            SELECT w.semester_id, w.week_no, w.parity, w.is_teaching
            FROM semester s
            JOIN study_week w ON w.semester_id = s.id AND w.week_no = (@date - s.starts_on) / 7 + 1
            WHERE @date BETWEEN s.starts_on AND s.ends_on
            """, new { date }, ct);
}

public sealed class LookupRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    /// <summary>Аудиторії для вибору кабінету викладача: «1-323 · комп'ютерний клас».</summary>
    public Task<IReadOnlyList<Lookup>> RoomsAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("""
            SELECT r.id, r.building || '-' || r.room_no || ' · ' || rt.name AS name
            FROM classroom r JOIN room_type rt ON rt.id = r.room_type_id
            ORDER BY r.building, length(r.room_no), r.room_no
            """, ct: ct);

    public Task<IReadOnlyList<Lookup>> CommissionsAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("SELECT id, name FROM cycle_commission ORDER BY name", ct: ct);

    public Task<IReadOnlyList<Lookup>> PositionsAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("SELECT id, name FROM staff_position ORDER BY id", ct: ct);

    public Task<IReadOnlyList<Lookup>> RoomTypesAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("SELECT id, name FROM room_type ORDER BY id", ct: ct);

    public Task<IReadOnlyList<Lookup>> SpecialtiesAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("SELECT id, code || ' ' || name AS name FROM specialty ORDER BY code", ct: ct);

    public Task<IReadOnlyList<Lookup>> ActiveTeachersAsync(CancellationToken ct = default) =>
        QueryAsync<Lookup>("SELECT id, short_name AS name FROM teacher WHERE dismissed_on IS NULL ORDER BY short_name", ct: ct);
}

public sealed class TeacherRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    private const string Filter = """
        WHERE (@search::text IS NULL OR full_name ILIKE '%' || @search || '%')
          AND (@commissionId::int IS NULL OR commission_id = @commissionId)
          AND (NOT @activeOnly OR is_active)
        """;

    public Task<IReadOnlyList<TeacherRow>> ListAsync(string? search, int? commissionId, bool activeOnly,
                                                      int offset, int limit, CancellationToken ct = default) =>
        QueryAsync<TeacherRow>($"""
            SELECT id, full_name, short_name, commission_id, commission, position, category::text AS category,
                   category_name, rate, hired_on, dismissed_on, is_active, is_commission_head
            FROM v_teacher
            {Filter}
            ORDER BY full_name, id
            OFFSET @offset LIMIT @limit
            """, new { search, commissionId, activeOnly, offset, limit }, ct);

    public Task<long> CountAsync(string? search, int? commissionId, bool activeOnly, CancellationToken ct = default) =>
        ScalarAsync<long>($"SELECT count(*) FROM v_teacher {Filter}", new { search, commissionId, activeOnly }, ct);

    public Task<TeacherRow?> GetAsync(int id, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<TeacherRow>("""
            SELECT t.id, t.last_name, t.first_name, t.patronymic, t.full_name, t.short_name,
                   t.commission_id, c.name AS commission, t.position_id, p.name AS position,
                   t.category::text AS category, fn_category_name(t.category) AS category_name,
                   t.rate, t.hired_on, t.dismissed_on, t.email, t.phone, t.office_id,
                   (t.dismissed_on IS NULL OR t.dismissed_on >= current_date) AS is_active,
                   coalesce(c.head_teacher_id = t.id, false) AS is_commission_head,
                   EXISTS (SELECT 1 FROM teacher_photo ph WHERE ph.teacher_id = t.id) AS has_photo
            FROM teacher t
            JOIN cycle_commission c ON c.id = t.commission_id
            JOIN staff_position p   ON p.id = t.position_id
            WHERE t.id = @id
            """, new { id }, ct);

    public Task<int> CreateAsync(TeacherInput t, CancellationToken ct = default) =>
        ScalarGuardedAsync<int>("""
            INSERT INTO teacher (last_name, first_name, patronymic, commission_id, position_id,
                                 category, rate, hired_on, dismissed_on, email, phone, office_id)
            VALUES (@LastName, @FirstName, @Patronymic, @CommissionId, @PositionId,
                    @Category::qualification_category, @Rate, @HiredOn, @DismissedOn, @Email, @Phone, @OfficeId)
            RETURNING id
            """, t, ct);

    public Task<int> UpdateAsync(int id, TeacherInput t, CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            UPDATE teacher
            SET last_name = @LastName, first_name = @FirstName, patronymic = @Patronymic,
                commission_id = @CommissionId, position_id = @PositionId,
                category = @Category::qualification_category, rate = @Rate,
                hired_on = @HiredOn, dismissed_on = @DismissedOn,
                email = @Email, phone = @Phone, office_id = @OfficeId
            WHERE id = @Id
            """, new { Id = id, t.LastName, t.FirstName, t.Patronymic, t.CommissionId, t.PositionId,
                       t.Category, t.Rate, t.HiredOn, t.DismissedOn, t.Email, t.Phone, t.OfficeId }, ct);

    public Task<int> DeleteAsync(int id, CancellationToken ct = default) =>
        ExecuteGuardedAsync("DELETE FROM teacher WHERE id = @id", new { id }, ct);
}

public sealed record TeacherInput(string LastName, string FirstName, string? Patronymic, int CommissionId,
                                  int PositionId, string Category, decimal Rate, DateOnly HiredOn, DateOnly? DismissedOn,
                                  string? Email, string? Phone, int? OfficeId);

public sealed class ClassroomRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    public Task<IReadOnlyList<ClassroomRow>> ListAsync(int? roomTypeId, int? semesterId, CancellationToken ct = default) =>
        QueryAsync<ClassroomRow>("""
            SELECT r.id, r.building, r.room_no, r.room_type_id, rt.name AS room_type, r.capacity, r.title,
                   (SELECT count(*) FROM schedule_slot s
                    WHERE s.semester_id = @semesterId AND s.classroom_id = r.id)::int AS slots_in_semester
            FROM classroom r
            JOIN room_type rt ON rt.id = r.room_type_id
            WHERE (@roomTypeId::int IS NULL OR r.room_type_id = @roomTypeId)
            ORDER BY r.building, lpad(r.room_no, 5, '0')
            """, new { roomTypeId, semesterId }, ct);

    public Task<ClassroomRow?> GetAsync(int id, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<ClassroomRow>("""
            SELECT r.id, r.building, r.room_no, r.room_type_id, rt.name AS room_type, r.capacity, r.title
            FROM classroom r JOIN room_type rt ON rt.id = r.room_type_id
            WHERE r.id = @id
            """, new { id }, ct);

    public Task<int> CreateAsync(ClassroomInput r, CancellationToken ct = default) =>
        ScalarGuardedAsync<int>("""
            INSERT INTO classroom (building, room_no, room_type_id, capacity, title)
            VALUES (@Building, @RoomNo, @RoomTypeId, @Capacity, @Title)
            RETURNING id
            """, r, ct);

    public Task<int> UpdateAsync(int id, ClassroomInput r, CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            UPDATE classroom
            SET building = @Building, room_no = @RoomNo, room_type_id = @RoomTypeId, capacity = @Capacity, title = @Title
            WHERE id = @Id
            """, new { Id = id, r.Building, r.RoomNo, r.RoomTypeId, r.Capacity, r.Title }, ct);

    public Task<int> DeleteAsync(int id, CancellationToken ct = default) =>
        ExecuteGuardedAsync("DELETE FROM classroom WHERE id = @id", new { id }, ct);
}

public sealed record ClassroomInput(int Building, string RoomNo, int RoomTypeId, int Capacity, string? Title);

public sealed class DisciplineRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    public Task<IReadOnlyList<DisciplineRow>> ListAsync(string? search, int? commissionId, CancellationToken ct = default) =>
        QueryAsync<DisciplineRow>("""
            SELECT d.id, d.name, d.short_name, d.commission_id, c.name AS commission,
                   d.profile_room_type_id, rt.name AS profile_room_type
            FROM discipline d
            JOIN cycle_commission c ON c.id = d.commission_id
            LEFT JOIN room_type rt  ON rt.id = d.profile_room_type_id
            WHERE (@search::text IS NULL OR d.name ILIKE '%' || @search || '%')
              AND (@commissionId::int IS NULL OR d.commission_id = @commissionId)
            ORDER BY d.name
            """, new { search, commissionId }, ct);

    public Task<DisciplineRow?> GetAsync(int id, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<DisciplineRow>("""
            SELECT d.id, d.name, d.short_name, d.commission_id, c.name AS commission,
                   d.profile_room_type_id, rt.name AS profile_room_type
            FROM discipline d
            JOIN cycle_commission c ON c.id = d.commission_id
            LEFT JOIN room_type rt  ON rt.id = d.profile_room_type_id
            WHERE d.id = @id
            """, new { id }, ct);

    public Task<int> CreateAsync(DisciplineInput d, CancellationToken ct = default) =>
        ScalarGuardedAsync<int>("""
            INSERT INTO discipline (name, short_name, commission_id, profile_room_type_id)
            VALUES (@Name, @ShortName, @CommissionId, @ProfileRoomTypeId)
            RETURNING id
            """, d, ct);

    public Task<int> UpdateAsync(int id, DisciplineInput d, CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            UPDATE discipline
            SET name = @Name, short_name = @ShortName, commission_id = @CommissionId, profile_room_type_id = @ProfileRoomTypeId
            WHERE id = @Id
            """, new { Id = id, d.Name, d.ShortName, d.CommissionId, d.ProfileRoomTypeId }, ct);

    public Task<int> DeleteAsync(int id, CancellationToken ct = default) =>
        ExecuteGuardedAsync("DELETE FROM discipline WHERE id = @id", new { id }, ct);
}

public sealed record DisciplineInput(string Name, string? ShortName, int CommissionId, int? ProfileRoomTypeId);

public sealed class GroupRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    private const string Select = """
        SELECT gy.group_id, gy.academic_year_id, gy.group_code, gy.course_no, gy.specialty_id,
               gy.specialty_code, gy.specialty, g.admission_year, g.group_no, g.study_years, g.students_count,
               s1.students_count AS subgroup1, s2.students_count AS subgroup2,
               g.curator_teacher_id, t.short_name AS curator
        FROM v_group_year gy
        JOIN study_group g    ON g.id = gy.group_id
        LEFT JOIN subgroup s1 ON s1.group_id = g.id AND s1.subgroup_no = 1
        LEFT JOIN subgroup s2 ON s2.group_id = g.id AND s2.subgroup_no = 2
        LEFT JOIN teacher t   ON t.id = g.curator_teacher_id
        """;

    public Task<IReadOnlyList<GroupRow>> ListAsync(int academicYearId, CancellationToken ct = default) =>
        QueryAsync<GroupRow>($"""
            {Select}
            WHERE gy.academic_year_id = @academicYearId
            ORDER BY gy.course_no, gy.specialty_code, g.group_no
            """, new { academicYearId }, ct);

    /// <summary>Група з шифром в останньому навчальному році, у якому вона навчається.</summary>
    public Task<GroupRow?> GetAsync(int groupId, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<GroupRow>($"""
            {Select}
            WHERE gy.group_id = @groupId
            ORDER BY gy.start_year DESC
            LIMIT 1
            """, new { groupId }, ct);

    /// <summary>Нова група разом із підгрупами в одній транзакції (сума перевіряється під час COMMIT).</summary>
    public Task<int> CreateAsync(GroupInput g, CancellationToken ct = default) =>
        GuardedAsync(async exec =>
        {
            var id = await ScalarAsync<int>("""
                INSERT INTO study_group (specialty_id, admission_year, group_no, study_years, students_count, curator_teacher_id)
                VALUES (@SpecialtyId, @AdmissionYear, @GroupNo, @StudyYears, @StudentsCount, @CuratorTeacherId)
                RETURNING id
                """, g, ct);
            if (g.Subgroup1 is not null && g.Subgroup2 is not null)
            {
                await exec("INSERT INTO subgroup (group_id, subgroup_no, students_count) VALUES (@id, 1, @s1), (@id, 2, @s2)",
                           new { id, s1 = g.Subgroup1, s2 = g.Subgroup2 });
            }
            return id;
        }, ct);

    public Task<int> UpdateAsync(int id, GroupInput g, CancellationToken ct = default) =>
        GuardedAsync(async exec =>
        {
            var n = await exec("""
                UPDATE study_group
                SET specialty_id = @SpecialtyId, admission_year = @AdmissionYear, group_no = @GroupNo,
                    study_years = @StudyYears, students_count = @StudentsCount, curator_teacher_id = @CuratorTeacherId
                WHERE id = @Id
                """, new { Id = id, g.SpecialtyId, g.AdmissionYear, g.GroupNo, g.StudyYears, g.StudentsCount, g.CuratorTeacherId });
            if (g.Subgroup1 is not null && g.Subgroup2 is not null)
            {
                await exec("""
                    INSERT INTO subgroup (group_id, subgroup_no, students_count)
                    VALUES (@id, 1, @s1), (@id, 2, @s2)
                    ON CONFLICT (group_id, subgroup_no) DO UPDATE SET students_count = EXCLUDED.students_count
                    """, new { id, s1 = g.Subgroup1, s2 = g.Subgroup2 });
            }
            else
            {
                await exec("DELETE FROM subgroup WHERE group_id = @id", new { id });
            }
            return n;
        }, ct);

    public Task<int> DeleteAsync(int id, CancellationToken ct = default) =>
        ExecuteGuardedAsync("DELETE FROM study_group WHERE id = @id", new { id }, ct);

    /// <summary>Групи, що навчаються в навчальному році семестру (для вибору в розкладі й навантаженні).</summary>
    public Task<IReadOnlyList<Lookup>> OptionsForSemesterAsync(int semesterId, CancellationToken ct = default) =>
        QueryAsync<Lookup>("""
            SELECT gy.group_id AS id, gy.group_code AS name
            FROM v_group_year gy
            JOIN semester s ON s.academic_year_id = gy.academic_year_id
            WHERE s.id = @semesterId
            ORDER BY gy.course_no, gy.specialty_code, gy.group_code
            """, new { semesterId }, ct);
}

public sealed record GroupInput(int SpecialtyId, int AdmissionYear, int GroupNo, int StudyYears, int StudentsCount,
                                int? Subgroup1, int? Subgroup2, int? CuratorTeacherId);
