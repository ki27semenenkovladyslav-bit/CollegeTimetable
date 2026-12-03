namespace Timetable.Domain;

/// <summary>Елемент випадного списку.</summary>
public sealed class Lookup
{
    public int Id { get; init; }
    public string Name { get; init; } = "";
}

public sealed class TeacherRow
{
    public int Id { get; init; }
    public string LastName { get; init; } = "";
    public string FirstName { get; init; } = "";
    public string? Patronymic { get; init; }
    public string FullName { get; init; } = "";
    public string ShortName { get; init; } = "";
    public int CommissionId { get; init; }
    public string Commission { get; init; } = "";
    public int PositionId { get; init; }
    public string Position { get; init; } = "";
    public string Category { get; init; } = "specialist";
    public string CategoryName { get; init; } = "";
    public decimal Rate { get; init; }
    public DateOnly HiredOn { get; init; }
    public DateOnly? DismissedOn { get; init; }
    public bool IsActive { get; init; }
    public bool IsCommissionHead { get; init; }
    public string? Email { get; init; }
    public string? Phone { get; init; }
    public int? OfficeId { get; init; }
    public bool HasPhoto { get; init; }
}

public sealed class ClassroomRow
{
    public int Id { get; init; }
    public int Building { get; init; }
    public string RoomNo { get; init; } = "";
    public int RoomTypeId { get; init; }
    public string RoomType { get; init; } = "";
    public int Capacity { get; init; }
    public string? Title { get; init; }
    public int SlotsInSemester { get; init; }
    public string Label => $"{Building}-{RoomNo}";
}

public sealed class DisciplineRow
{
    public int Id { get; init; }
    public string Name { get; init; } = "";
    public string? ShortName { get; init; }
    public int CommissionId { get; init; }
    public string Commission { get; init; } = "";
    public int? ProfileRoomTypeId { get; init; }
    public string? ProfileRoomType { get; init; }
}

public sealed class GroupRow
{
    public int GroupId { get; init; }
    public int AcademicYearId { get; init; }
    public string GroupCode { get; init; } = "";
    public int CourseNo { get; init; }
    public int SpecialtyId { get; init; }
    public string SpecialtyCode { get; init; } = "";
    public string Specialty { get; init; } = "";
    public int AdmissionYear { get; init; }
    public int GroupNo { get; init; }
    public int StudyYears { get; init; }
    public int StudentsCount { get; init; }
    public int? Subgroup1 { get; init; }
    public int? Subgroup2 { get; init; }
    public int? CuratorTeacherId { get; init; }
    public string? Curator { get; init; }
}

public sealed class SemesterRow
{
    public int Id { get; init; }
    public int AcademicYearId { get; init; }
    public string AcademicYear { get; init; } = "";
    public int StartYear { get; init; }
    public int Term { get; init; }
    public DateOnly StartsOn { get; init; }
    public DateOnly EndsOn { get; init; }
    public string Label => $"{AcademicYear}, {Term}-й семестр";
}

public sealed class AcademicYearRow
{
    public int Id { get; init; }
    public int StartYear { get; init; }
    public string Name { get; init; } = "";
}

public sealed class PairSlotRow
{
    public int PairNo { get; init; }
    public TimeOnly StartsAt { get; init; }
    public TimeOnly EndsAt { get; init; }
}


public sealed class DashboardStats
{
    public string SemesterLabel { get; init; } = "";
    public int Groups { get; init; }
    public int ActiveTeachers { get; init; }
    public int Classrooms { get; init; }
    public int Slots { get; init; }
    public long LessonsTotal { get; init; }
    public long LessonsConducted { get; init; }
    public long LessonsReplaced { get; init; }
    public long LessonsCancelled { get; init; }
    public int TeachersOverNorm { get; init; }
    public int UnassignedItems { get; init; }
}

/// <summary>Заняття сьогодні на одній парі дзвінків (огляд навчальної частини).</summary>
public sealed class PairLoadRow
{
    public int PairNo { get; init; }
    public TimeOnly StartsAt { get; init; }
    public TimeOnly EndsAt { get; init; }
    public int Total { get; init; }
    public int Conducted { get; init; }
    public int Replaced { get; init; }
    public int Cancelled { get; init; }

    public int Planned => Total - Conducted - Replaced - Cancelled;
}

/// <summary>Межі семестру й кількість тижнів (усіх і навчальних).</summary>
public sealed class SemesterProgressRow
{
    public DateOnly StartsOn { get; init; }
    public DateOnly EndsOn { get; init; }
    public int WeeksTotal { get; init; }
    public int TeachingWeeks { get; init; }
}

/// <summary>Лічильники бічного меню навчальної частини.</summary>
public sealed class NavCounters
{
    /// <summary>Скасування й заміни сьогодні.</summary>
    public int TodayEvents { get; init; }

    /// <summary>Рядки плану семестру без повного розподілу годин.</summary>
    public int UnassignedItems { get; init; }

    /// <summary>Викладачі з річним навантаженням понад норму ставки.</summary>
    public int TeachersOverNorm { get; init; }
}

/// <summary>Зайнятість аудиторій у клітинці розкладу (день тижня × пара) за семестр.</summary>
public sealed class RoomHeatCell
{
    public int DayOfWeek { get; init; }
    public int PairNo { get; init; }
    public int Busy { get; init; }
}
