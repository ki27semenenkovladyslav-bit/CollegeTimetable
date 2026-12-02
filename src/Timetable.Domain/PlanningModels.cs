namespace Timetable.Domain;

/// <summary>Рядок навчального плану групи з підсумками розподілу (v_curriculum_coverage).</summary>
public sealed class CurriculumRow
{
    public int CurriculumItemId { get; init; }
    public int DisciplineId { get; init; }
    public string Discipline { get; init; } = "";
    public int CommissionId { get; init; }
    public string LessonTypeCode { get; init; } = "";
    public string LessonType { get; init; } = "";
    public bool IsScheduled { get; init; }
    public int PlanHours { get; init; }
    public bool BySubgroups { get; init; }
    public int TeacherHoursNeeded { get; init; }
    public int AssignedHours { get; init; }
    public int UnassignedHours { get; init; }
    public int ScheduledHours { get; init; }
}

/// <summary>Закріплення навантаження за викладачем (v_workload_status).</summary>
public sealed class AssignmentRow
{
    public int WorkloadId { get; init; }
    public int CurriculumItemId { get; init; }
    public int SemesterId { get; init; }
    public int GroupId { get; init; }
    public int? SubgroupNo { get; init; }
    public int TeacherId { get; init; }
    public string Teacher { get; init; } = "";
    public string Discipline { get; init; } = "";
    public string LessonTypeCode { get; init; } = "";
    public string LessonType { get; init; } = "";
    public bool IsScheduled { get; init; }
    public int Hours { get; init; }
    public int ScheduledHours { get; init; }
    public int RemainingHours { get; init; }

    public string Label =>
        $"{Discipline} · {LessonType}{(SubgroupNo is null ? "" : $" · пг{SubgroupNo}")} · {Teacher} (залишилось {RemainingHours} год)";
}

/// <summary>Викладач для призначення навантаження: норма та вже розподілені години року.</summary>
public sealed class TeacherOption
{
    public int Id { get; init; }
    public string ShortName { get; init; } = "";
    public int CommissionId { get; init; }
    public int NormHours { get; init; }
    public int AssignedHours { get; init; }
}

/// <summary>Річне навантаження викладача (v_teacher_load).</summary>
public sealed class TeacherLoadRow
{
    public int TeacherId { get; init; }
    public string ShortName { get; init; } = "";
    public int CommissionId { get; init; }
    public string Commission { get; init; } = "";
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
    public decimal LoadPct { get; init; }
    public string LoadStatus { get; init; } = "";
}
