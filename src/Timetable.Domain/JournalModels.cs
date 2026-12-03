namespace Timetable.Domain;

/// <summary>Заняття журналу в людиночитаному вигляді (представлення v_lesson).</summary>
public sealed class LessonView
{
    public long Id { get; init; }
    public DateOnly LessonDate { get; init; }
    public string Status { get; init; } = LessonStatuses.Planned;
    public string StatusName { get; init; } = "";
    public int SlotId { get; init; }
    public int SemesterId { get; init; }
    public int DayOfWeek { get; init; }
    public int PairNo { get; init; }
    public TimeOnly StartsAt { get; init; }
    public TimeOnly EndsAt { get; init; }
    public string WeekKind { get; init; } = "";
    public int GroupId { get; init; }
    public string GroupCode { get; init; } = "";
    public int? SubgroupNo { get; init; }
    public string Discipline { get; init; } = "";
    public string DisciplineShort { get; init; } = "";
    public string LessonTypeCode { get; init; } = "";
    public string LessonType { get; init; } = "";
    public int TeacherId { get; init; }
    public string Teacher { get; init; } = "";
    public int? SubstituteTeacherId { get; init; }
    public string? Substitute { get; init; }
    public int ClassroomId { get; init; }
    public string Classroom { get; init; } = "";

    /// <summary>Причина скасування (лише для статусу cancelled).</summary>
    public string? CancelReason { get; init; }

    /// <summary>Примітка (лише в журналі диспетчера; публічним ролям недоступна).</summary>
    public string? Note { get; init; }

    public string GroupLabel => SubgroupNo is null ? GroupCode : $"{GroupCode} пг{SubgroupNo}";
}

public static class LessonStatuses
{
    public const string Planned = "planned";
    public const string Conducted = "conducted";
    public const string Cancelled = "cancelled";
    public const string Replaced = "replaced";
}

/// <summary>Кандидат на заміну (fn_substitute_candidates).</summary>
public sealed class SubstituteCandidate
{
    public int TeacherId { get; init; }
    public string ShortName { get; init; } = "";
    public bool SameCommission { get; init; }
}

/// <summary>Навчальний тиждень семестру, на який припадає дата.</summary>
public sealed class StudyWeekInfo
{
    public int SemesterId { get; init; }
    public int WeekNo { get; init; }
    public int Parity { get; init; }
    public bool IsTeaching { get; init; }

    public string ParityName => Parity == 1 ? "чисельник" : "знаменник";
}

/// <summary>Викладач у власному кабінеті.</summary>
public sealed class TeacherInfo
{
    public int Id { get; init; }
    public string FullName { get; init; } = "";
    public string ShortName { get; init; } = "";
    public string Commission { get; init; } = "";
}

/// <summary>Річне навантаження поточного викладача (v_my_load).</summary>
public sealed class MyLoadRow
{
    public int TeacherId { get; init; }
    public int AcademicYearId { get; init; }
    public string AcademicYear { get; init; } = "";
    public decimal Rate { get; init; }
    public int NormHours { get; init; }
    public int HardLimitHours { get; init; }
    public int AssignedHours { get; init; }
    public int ClassroomHours { get; init; }
    public int OtherHours { get; init; }
    public int TimetableHours { get; init; }
    public int ConductedHours { get; init; }
    public int SubstitutionHours { get; init; }
    public decimal LoadPct { get; init; }
    public string LoadStatus { get; init; } = "";
}

/// <summary>Закріплення навантаження поточного викладача (v_my_workload).</summary>
public sealed class MyWorkloadRow
{
    public int WorkloadId { get; init; }
    public int SemesterId { get; init; }
    public int AcademicYearId { get; init; }
    public int Term { get; init; }
    public int GroupId { get; init; }
    public string GroupCode { get; init; } = "";
    public int? SubgroupNo { get; init; }
    public string Discipline { get; init; } = "";
    public string LessonTypeCode { get; init; } = "";
    public string LessonType { get; init; } = "";
    public bool IsScheduled { get; init; }
    public int Hours { get; init; }
    public int ScheduledHours { get; init; }
    public int ConductedHours { get; init; }
}

/// <summary>Група студента.</summary>
public sealed class StudentGroupInfo
{
    public int GroupId { get; init; }
    public string GroupCode { get; init; } = "";
    public int CourseNo { get; init; }
    public string SpecialtyCode { get; init; } = "";
    public string Specialty { get; init; } = "";
}

/// <summary>Дисципліна групи з викладачем (v_group_discipline — без годин).</summary>
public sealed class GroupDisciplineRow
{
    public string Discipline { get; init; } = "";
    public int LessonTypeId { get; init; }
    public string LessonTypeCode { get; init; } = "";
    public string LessonType { get; init; } = "";
    public int? SubgroupNo { get; init; }
    public int TeacherId { get; init; }
    public string Teacher { get; init; } = "";
    public string TeacherFullName { get; init; } = "";
}

/// <summary>Запис аудиту (v_change_log): хто, коли, що і як змінено.</summary>
public sealed class ChangeLogRow
{
    public long Id { get; init; }
    public DateTime ChangedAt { get; init; }
    public string DbUser { get; init; } = "";
    public string? AppUser { get; init; }
    public string TableName { get; init; } = "";
    public string TableTitle { get; init; } = "";
    public string Operation { get; init; } = "";
    public string OperationName { get; init; } = "";
    public long RowId { get; init; }
    public string? Subject { get; init; }
    public string? Details { get; init; }
}

/// <summary>Фільтри сторінки «Історія змін».</summary>
public sealed record ChangeLogFilter(string? Table, string? Operation, string? User, bool AppOnly);
