using Timetable.Domain;

namespace Timetable.Data.Repositories;

/// <summary>
/// Особи: профілі викладачів, контингент студентів, фото, самообслуговування (власні контакти й фото).
/// Межі видимості задає БД: колонкові права (контакти), RLS на student і student_photo (лише своя група
/// або групи, де викладач веде заняття). Запити просять лише ті колонки, які дозволено ролі, —
/// інакше БД відповіла б 42501.
/// </summary>
public sealed class PeopleRepository(UnitOfWork uow) : RepositoryBase(uow)
{
    /// <summary>Профіль викладача; <paramref name="role"/> визначає, які колонки дозволено читати.</summary>
    public Task<TeacherProfile?> TeacherAsync(int id, AppRole role, CancellationToken ct = default)
    {
        var contacts = role switch
        {
            AppRole.Dispatcher or AppRole.Admin or AppRole.Teacher =>
                ", t.email, t.phone, r.building || '-' || r.room_no AS office",
            AppRole.Student => ", t.email, r.building || '-' || r.room_no AS office",
            _ => ""
        };
        var staff = role.IsStaff()
            ? """
              , p.name AS position, fn_category_name(t.category) AS category_name, t.rate, t.hired_on,
              (t.dismissed_on IS NULL OR t.dismissed_on >= current_date) AS is_active
              """
            : "";
        var joins = (contacts.Length > 0 ? " LEFT JOIN classroom r ON r.id = t.office_id" : "")
                    + (staff.Length > 0 ? " JOIN staff_position p ON p.id = t.position_id" : "");
        return QuerySingleOrDefaultAsync<TeacherProfile>($"""
            SELECT t.id, t.full_name, t.short_name, c.name AS commission,
                   EXISTS (SELECT 1 FROM teacher_photo ph WHERE ph.teacher_id = t.id) AS has_photo
                   {contacts}{staff}
            FROM teacher t
            JOIN cycle_commission c ON c.id = t.commission_id{joins}
            WHERE t.id = @id
            """, new { id }, ct);
    }

    /// <summary>Що викладач веде в семестрі: дисципліни й групи з розкладу (v_timetable — публічне).</summary>
    public Task<IReadOnlyList<TeacherCourseRow>> TeacherCoursesAsync(int teacherId, int semesterId, CancellationToken ct = default) =>
        QueryAsync<TeacherCourseRow>("""
            SELECT vt.discipline, vt.lesson_type,
                   string_agg(DISTINCT vt.group_code || coalesce(' пг' || vt.subgroup_no, ''), ', ') AS groups,
                   count(*)::int AS slots
            FROM v_timetable vt
            WHERE vt.teacher_id = @teacherId AND vt.semester_id = @semesterId
            GROUP BY vt.discipline, vt.lesson_type
            ORDER BY vt.discipline, vt.lesson_type
            """, new { teacherId, semesterId }, ct);

    /// <summary>Одногрупники поточного студента (RLS p_student_classmates): ПІБ, підгрупа, наявність фото.</summary>
    public Task<IReadOnlyList<StudentRow>> ClassmatesAsync(CancellationToken ct = default) =>
        QueryAsync<StudentRow>("""
            SELECT s.id, s.group_id, s.subgroup_no, s.full_name, s.short_name,
                   EXISTS (SELECT 1 FROM student_photo ph WHERE ph.student_id = s.id) AS has_photo
            FROM student s
            WHERE s.group_id = fn_app_group_id()
            ORDER BY s.last_name, s.first_name
            """, ct: ct);

    /// <summary>Контингент групи для навчальної частини: усі поля.</summary>
    public Task<IReadOnlyList<StudentRow>> GroupStudentsAsync(int groupId, CancellationToken ct = default) =>
        QueryAsync<StudentRow>("""
            SELECT s.id, s.group_id, s.subgroup_no, s.full_name, s.short_name, s.record_book_no, s.birth_date,
                   s.email, s.phone,
                   EXISTS (SELECT 1 FROM student_photo ph WHERE ph.student_id = s.id) AS has_photo
            FROM student s
            WHERE s.group_id = @groupId
            ORDER BY s.last_name, s.first_name
            """, new { groupId }, ct);

    public Task<MyStudentProfile?> MyStudentAsync(CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<MyStudentProfile>("""
            SELECT m.id, m.group_id, m.subgroup_no, m.full_name, m.record_book_no, m.birth_date, m.email, m.phone,
                   EXISTS (SELECT 1 FROM student_photo ph WHERE ph.student_id = m.id) AS has_photo
            FROM v_my_student m
            """, ct: ct);

    public Task<MyTeacherContacts?> MyTeacherContactsAsync(CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<MyTeacherContacts>("""
            SELECT t.email, t.phone, EXISTS (SELECT 1 FROM teacher_photo ph WHERE ph.teacher_id = t.id) AS has_photo
            FROM teacher t
            WHERE t.id = fn_app_teacher_id()
            """, ct: ct);

    // ---------------------------------------------------------------- фото
    public Task<PhotoRow?> TeacherPhotoAsync(int teacherId, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<PhotoRow>(
            "SELECT content, content_type, updated_at FROM teacher_photo WHERE teacher_id = @teacherId", new { teacherId }, ct);

    /// <summary>Фото студента — лише якщо студент видимий ролі (RLS на student_photo).</summary>
    public Task<PhotoRow?> StudentPhotoAsync(int studentId, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<PhotoRow>(
            "SELECT content, content_type, updated_at FROM student_photo WHERE student_id = @studentId", new { studentId }, ct);

    public Task<string?> TeacherNameAsync(int teacherId, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<string>("SELECT full_name FROM teacher WHERE id = @teacherId", new { teacherId }, ct);

    public Task<string?> StudentNameAsync(int studentId, CancellationToken ct = default) =>
        QuerySingleOrDefaultAsync<string>("SELECT full_name FROM student WHERE id = @studentId", new { studentId }, ct);

    /// <summary>Особа поточного облікового запису: (викладач, студент).</summary>
    public async Task<(int? TeacherId, int? StudentId)> MeAsync(CancellationToken ct = default)
    {
        var row = await QuerySingleOrDefaultAsync<MeRow>(
            "SELECT fn_app_teacher_id() AS teacher_id, fn_app_student_id() AS student_id", ct: ct);
        return (row?.TeacherId, row?.StudentId);
    }

    private sealed class MeRow
    {
        public int? TeacherId { get; init; }
        public int? StudentId { get; init; }
    }

    // ---------------------------------------------------------------- самообслуговування (SECURITY DEFINER)
    public Task<int> SetMyContactsAsync(string? email, string? phone, CancellationToken ct = default) =>
        ExecuteGuardedAsync("SELECT fn_app_set_my_contacts(@email, @phone)", new { email, phone }, ct);

    public Task<int> SetMyPhotoAsync(byte[] content, string contentType, CancellationToken ct = default) =>
        ExecuteGuardedAsync("SELECT fn_app_set_my_photo(@content, @contentType)", new { content, contentType }, ct);

    public Task<int> DeleteMyPhotoAsync(CancellationToken ct = default) =>
        ExecuteGuardedAsync("SELECT fn_app_delete_my_photo()", ct: ct);

    // ---------------------------------------------------------------- адміністратор
    public Task<int> SetTeacherPhotoAsync(int teacherId, byte[] content, string contentType, CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            INSERT INTO teacher_photo (teacher_id, content_type, content) VALUES (@teacherId, @contentType, @content)
            ON CONFLICT (teacher_id) DO UPDATE
                SET content_type = EXCLUDED.content_type, content = EXCLUDED.content, updated_at = now()
            """, new { teacherId, content, contentType }, ct);

    public Task<int> DeleteTeacherPhotoAsync(int teacherId, CancellationToken ct = default) =>
        ExecuteGuardedAsync("DELETE FROM teacher_photo WHERE teacher_id = @teacherId", new { teacherId }, ct);

    public Task<int> SetStudentPhotoAsync(int studentId, byte[] content, string contentType, CancellationToken ct = default) =>
        ExecuteGuardedAsync("""
            INSERT INTO student_photo (student_id, content_type, content) VALUES (@studentId, @contentType, @content)
            ON CONFLICT (student_id) DO UPDATE
                SET content_type = EXCLUDED.content_type, content = EXCLUDED.content, updated_at = now()
            """, new { studentId, content, contentType }, ct);

    public Task<int> DeleteStudentPhotoAsync(int studentId, CancellationToken ct = default) =>
        ExecuteGuardedAsync("DELETE FROM student_photo WHERE student_id = @studentId", new { studentId }, ct);
}
