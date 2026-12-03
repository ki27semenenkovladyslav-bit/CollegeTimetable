namespace Timetable.Domain;

/// <summary>Профіль викладача. Набір полів залежить від ролі (колонкові права БД): контакти
/// бачать не всі, кадрові дані — лише навчальна частина.</summary>
public sealed class TeacherProfile
{
    public int Id { get; init; }
    public string FullName { get; init; } = "";
    public string ShortName { get; init; } = "";
    public string Commission { get; init; } = "";
    public bool HasPhoto { get; init; }
    public string? Email { get; init; }
    public string? Phone { get; init; }
    public string? Office { get; init; }
    public string? Position { get; init; }
    public string? CategoryName { get; init; }
    public decimal? Rate { get; init; }
    public DateOnly? HiredOn { get; init; }
    public bool? IsActive { get; init; }
}

/// <summary>Що викладач веде в семестрі (за розкладом).</summary>
public sealed class TeacherCourseRow
{
    public string Discipline { get; init; } = "";
    public string LessonType { get; init; } = "";
    public string Groups { get; init; } = "";
    public int Slots { get; init; }
}

/// <summary>Студент у списку групи. Кадрові поля (залікова книжка, контакти) — лише для навчальної частини.</summary>
public sealed class StudentRow
{
    public int Id { get; init; }
    public int GroupId { get; init; }
    public int? SubgroupNo { get; init; }
    public string FullName { get; init; } = "";
    public string ShortName { get; init; } = "";
    public bool HasPhoto { get; init; }
    public string? RecordBookNo { get; init; }
    public DateOnly? BirthDate { get; init; }
    public string? Email { get; init; }
    public string? Phone { get; init; }
}

/// <summary>Власний профіль студента (v_my_student).</summary>
public sealed class MyStudentProfile
{
    public int Id { get; init; }
    public int GroupId { get; init; }
    public int? SubgroupNo { get; init; }
    public string FullName { get; init; } = "";
    public string RecordBookNo { get; init; } = "";
    public DateOnly BirthDate { get; init; }
    public string? Email { get; init; }
    public string? Phone { get; init; }
    public bool HasPhoto { get; init; }
}

/// <summary>Власні контакти викладача (для форми в кабінеті).</summary>
public sealed class MyTeacherContacts
{
    public string? Email { get; init; }
    public string? Phone { get; init; }
    public bool HasPhoto { get; init; }
}

/// <summary>Фото особи з БД.</summary>
public sealed class PhotoRow
{
    public byte[] Content { get; init; } = [];
    public string ContentType { get; init; } = "";
    public DateTime UpdatedAt { get; init; }
}
