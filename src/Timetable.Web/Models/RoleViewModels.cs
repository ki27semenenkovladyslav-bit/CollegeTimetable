using System.ComponentModel.DataAnnotations;
using Timetable.Domain;

namespace Timetable.Web.Models;

/// <summary>Тиждень (Пн–Сб) занять журналу для сітки викладача чи студента.</summary>
public sealed class WeekView
{
    public DateOnly Monday { get; init; }
    public DateOnly Today { get; init; }
    public IReadOnlyList<PairSlotRow> Pairs { get; init; } = [];
    public IReadOnlyList<LessonView> Lessons { get; init; } = [];
    public StudyWeekInfo? Week { get; init; }

    /// <summary>Сітка викладача: у клітинці група; сітка студента: викладач.</summary>
    public bool TeacherPerspective { get; init; }

    /// <summary>Викладач, чия це сітка (щоб відрізнити його заміни від власних занять).</summary>
    public int? MeTeacherId { get; init; }

    /// <summary>Дія сторінки для навігації тижнями.</summary>
    public string Action { get; init; } = "Index";

    /// <summary>Дія експорту тижня в iCalendar (.ics); null — кнопки експорту немає.</summary>
    public string? IcsAction { get; init; }

    public DateOnly Saturday => Monday.AddDays(5);

    public IEnumerable<DateOnly> Days =>
        Enumerable.Range(0, Lessons.Any(l => l.LessonDate == Saturday) ? 6 : 5).Select(i => Monday.AddDays(i));

    public IEnumerable<LessonView> At(DateOnly day, int pair) =>
        Lessons.Where(l => l.LessonDate == day && l.PairNo == pair);

    public string Label => $"{Monday:dd.MM} – {Saturday:dd.MM.yyyy}";

    public bool IsCurrent => Today >= Monday && Today <= Saturday.AddDays(1);

    public static DateOnly MondayOf(DateOnly date) => date.AddDays(-(((int)date.DayOfWeek + 6) % 7));

    public static string Iso(DateOnly date) => date.ToString("yyyy-MM-dd");

    public static readonly string[] DayNames = ["Неділя", "Понеділок", "Вівторок", "Середа", "Четвер", "П'ятниця", "Субота"];
}

public sealed class CabinetPageModel
{
    public TeacherInfo? Teacher { get; init; }
    public MyTeacherContacts? Contacts { get; init; }
    public WeekView Week { get; init; } = new();
    public MyLoadRow? Load { get; init; }
    public IReadOnlyList<MyWorkloadRow> Workload { get; init; } = [];
    public string? AcademicYear { get; init; }

    /// <summary>Найраніша дата, за яку журнал ще відкритий для викладача (null — без обмеження).</summary>
    public DateOnly? EditFrom { get; init; }

    /// <summary>Власне заняття (не заміна і не передане на заміну).</summary>
    public bool IsOwn(LessonView lesson) =>
        Teacher is not null && lesson.TeacherId == Teacher.Id && lesson.Status != LessonStatuses.Replaced;

    /// <summary>Журнал за дату заняття закрито (старше за вікно policy.journal_edit_days).</summary>
    public bool IsClosed(LessonView lesson) => EditFrom is { } from && lesson.LessonDate < from;

    /// <summary>Статус можна змінити: власне заняття у відкритому вікні журналу (те саме перевіряє RLS).</summary>
    public bool CanMark(LessonView lesson) => IsOwn(lesson) && !IsClosed(lesson);
}

public sealed class StudentPageModel
{
    public StudentGroupInfo? Group { get; init; }
    public MyStudentProfile? Me { get; init; }
    public IReadOnlyList<StudentRow> Classmates { get; init; } = [];
    public WeekView Week { get; init; } = new();
    public IReadOnlyList<GroupDisciplineRow> Disciplines { get; init; } = [];
    public string? SemesterLabel { get; init; }

    /// <summary>Дисципліни з видами занять і викладачами (одна дисципліна — один рядок).</summary>
    public IEnumerable<IGrouping<string, GroupDisciplineRow>> ByDiscipline => Disciplines.GroupBy(d => d.Discipline);
}

public sealed class JournalPageModel
{
    public DateOnly Date { get; init; }
    public DateOnly Today { get; init; }
    public GridMode Mode { get; init; }
    public IReadOnlyList<Lookup> Entities { get; init; } = [];
    public int? EntityId { get; init; }
    public IReadOnlyList<LessonView> Lessons { get; init; } = [];
    public StudyWeekInfo? Week { get; init; }

    public DateOnly PrevDay => Date.AddDays(Date.DayOfWeek == DayOfWeek.Monday ? -2 : -1);
    public DateOnly NextDay => Date.AddDays(Date.DayOfWeek == DayOfWeek.Saturday ? 2 : 1);
}

public sealed class UsersPageModel
{
    public IReadOnlyList<AccountRow> Rows { get; init; } = [];
    public int? CurrentUserId { get; init; }
}

public sealed class UserForm
{
    public int? Id { get; set; }

    [Required(ErrorMessage = "Вкажіть логін")]
    [Display(Name = "Логін")]
    public string Login { get; set; } = "";

    [Display(Name = "Ім'я для показу")]
    public string? DisplayName { get; set; }

    [Display(Name = "Роль")]
    public AppRole Role { get; set; } = AppRole.Viewer;

    [Display(Name = "Викладач")]
    public int? TeacherId { get; set; }

    [Display(Name = "Група")]
    public int? GroupId { get; set; }

    [DataType(DataType.Password)]
    [Display(Name = "Пароль")]
    public string? Password { get; set; }

    /// <summary>Власний обліковий запис адміністратора: роль змінювати не можна.</summary>
    public bool IsSelf { get; set; }

    public IReadOnlyList<Lookup> Teachers { get; set; } = [];
    public IReadOnlyList<Lookup> Groups { get; set; } = [];

    public bool IsNew => Id is null;

    /// <summary>Прив'язка лише для відповідної ролі (інші значення відкидаються).</summary>
    public AccountInput ToInput() => new(Login, DisplayName, Role,
        Role == AppRole.Teacher ? TeacherId : null,
        Role == AppRole.Student ? GroupId : null,
        Password);

    public static UserForm From(AccountRow a, bool isSelf) => new()
    {
        Id = a.Id, Login = a.Login, DisplayName = a.DisplayName, Role = a.AppRole,
        TeacherId = a.TeacherId, GroupId = a.GroupId, IsSelf = isSelf
    };
}

public sealed class HistoryPageModel
{
    public IReadOnlyList<ChangeLogRow> Rows { get; init; } = [];
    public IReadOnlyList<string> Users { get; init; } = [];
    public ChangeLogFilter Filter { get; init; } = new(null, null, null, true);
    public long? Before { get; init; }

    /// <summary>id останнього рядка сторінки — межа для «Старіші» (null — далі записів немає).</summary>
    public long? NextBefore { get; init; }

    public static readonly IReadOnlyList<(string Value, string Title)> Tables =
        [("lesson_occurrence", "Журнал занять"), ("schedule_slot", "Розклад"), ("workload_assignment", "Навантаження"),
         ("app_user", "Користувачі")];

    public static readonly IReadOnlyList<(string Value, string Title)> Operations =
        [("INSERT", "додано"), ("UPDATE", "змінено"), ("DELETE", "видалено")];
}
