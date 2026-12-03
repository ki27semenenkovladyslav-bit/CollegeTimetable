using Timetable.Domain;

namespace Timetable.Web.Models;

/// <summary>Дані «дзвінка» бічного меню: пари дзвінків і навчальний тиждень сьогодні.</summary>
public sealed record BellModel(IReadOnlyList<PairSlotRow> Pairs, StudyWeekInfo? Week, DateOnly Today)
{
    /// <summary>«1,08:30,09:50;2,10:00,11:20;…» — для ui.js.</summary>
    public string PairsData => string.Join(";", Pairs.Select(p => $"{p.PairNo},{p.StartsAt:HH\\:mm},{p.EndsAt:HH\\:mm}"));

    public string WeekLabel => Week is null
        ? "Поза навчальним семестром"
        : Week.IsTeaching
            ? $"{Week.WeekNo}-й тиждень, {Week.ParityName}"
            : $"{Week.WeekNo}-й тиждень, ненавчальний";
}

/// <summary>Профіль викладача: картка, що він веде в семестрі.</summary>
public sealed class TeacherProfilePage
{
    public TeacherProfile Profile { get; init; } = new();
    public IReadOnlyList<TeacherCourseRow> Courses { get; init; } = [];
    public bool CanEdit { get; init; }
    public bool CanSeeTimetable { get; init; }
    public int SemesterId { get; init; }
}

/// <summary>Контингент групи (навчальна частина).</summary>
public sealed class GroupStudentsPage
{
    public int GroupId { get; init; }
    public string GroupName { get; init; } = "";
    public IReadOnlyList<StudentRow> Students { get; init; } = [];
    public bool CanEdit { get; init; }
}

/// <summary>Картка «Мій профіль» (кабінет викладача, сторінка групи студента).</summary>
public sealed record ProfileCardModel(string FullName, string Caption, string PhotoUrl, bool HasPhoto,
                                      string? Email, string? Phone, string ReturnUrl, IReadOnlyList<(string Label, string Value)> Facts);
