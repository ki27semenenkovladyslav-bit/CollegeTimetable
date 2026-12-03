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
