namespace Timetable.Domain;

/// <summary>Режим перегляду сітки розкладу.</summary>
public enum GridMode
{
    Group,
    Teacher,
    Classroom
}

/// <summary>Тижні слоту: щотижня, чисельник, знаменник (у БД — int4range [1,3), [1,2), [2,3)).</summary>
public enum WeekKind
{
    Weekly,
    Numerator,
    Denominator
}

public static class WeekKinds
{
    /// <summary>Літерал діапазону для параметра <c>@weeks::int4range</c>.</summary>
    public static string ToRange(this WeekKind kind) => kind switch
    {
        WeekKind.Numerator => "[1,2)",
        WeekKind.Denominator => "[2,3)",
        _ => "[1,3)"
    };

    public static string ToDisplayName(this WeekKind kind) => kind switch
    {
        WeekKind.Numerator => "чисельник",
        WeekKind.Denominator => "знаменник",
        _ => "щотижня"
    };
}

/// <summary>Слот розкладу в людиночитаному вигляді (v_timetable).</summary>
public sealed class SlotView
{
    public int SlotId { get; init; }
    public int SemesterId { get; init; }
    public int DayOfWeek { get; init; }
    public string DayName { get; init; } = "";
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
    public int ClassroomId { get; init; }
    public string Classroom { get; init; } = "";
}

/// <summary>Слот, з яким конфліктує кандидат (fn_slot_conflicts).</summary>
public sealed class SlotConflict
{
    public int SlotId { get; init; }
    public string[] Reasons { get; init; } = [];
    public string GroupCode { get; init; } = "";
    public int? SubgroupNo { get; init; }
    public string Discipline { get; init; } = "";
    public string LessonType { get; init; } = "";
    public string Teacher { get; init; } = "";
    public string Classroom { get; init; } = "";
    public string WeekKind { get; init; } = "";
}

/// <summary>Вільна аудиторія, придатна для навантаження (fn_free_rooms_for).</summary>
public sealed class FreeRoom
{
    public int ClassroomId { get; init; }
    public string Label { get; init; } = "";
    public string RoomType { get; init; } = "";
    public int Capacity { get; init; }
}

/// <summary>Кандидат у слот розкладу.</summary>
public sealed record NewSlot(int WorkloadId, int DayOfWeek, int PairNo, WeekKind Weeks, int ClassroomId);
