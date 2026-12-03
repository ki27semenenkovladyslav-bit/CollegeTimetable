using System.ComponentModel.DataAnnotations;
using Microsoft.AspNetCore.Mvc.ModelBinding;
using Microsoft.AspNetCore.Mvc.Rendering;
using Timetable.Data.Repositories;
using Timetable.Domain;

namespace Timetable.Web.Models;

public sealed class LoginForm
{
    [Required(ErrorMessage = "Вкажіть логін")]
    [Display(Name = "Логін")]
    public string Login { get; set; } = "";

    [Required(ErrorMessage = "Вкажіть пароль")]
    [DataType(DataType.Password)]
    [Display(Name = "Пароль")]
    public string Password { get; set; } = "";

    public string? ReturnUrl { get; set; }

    /// <summary>Панель швидкого демо-входу (лише Development).</summary>
    [BindNever]
    public bool DemoEnabled { get; set; }

    /// <summary>Пароль демо-користувачів задано в конфігурації — вхід в 1 клік.</summary>
    [BindNever]
    public bool DemoOneClick { get; set; }
}

public sealed class PageInfo
{
    public int Page { get; init; } = 1;
    public int PageSize { get; init; } = 50;
    public long Total { get; init; }
    public int Pages => (int)Math.Max(1, Math.Ceiling(Total / (double)PageSize));
    public int Offset => (Page - 1) * PageSize;
}

public sealed class TeacherIndexModel
{
    public IReadOnlyList<TeacherRow> Rows { get; init; } = [];
    public IReadOnlyList<Lookup> Commissions { get; init; } = [];
    public string? Search { get; init; }
    public int? CommissionId { get; init; }
    public bool ActiveOnly { get; init; } = true;
    public PageInfo Paging { get; init; } = new();
}

public sealed class TeacherForm
{
    public int? Id { get; set; }

    [Required(ErrorMessage = "Вкажіть прізвище")]
    [Display(Name = "Прізвище")]
    public string LastName { get; set; } = "";

    [Required(ErrorMessage = "Вкажіть ім'я")]
    [Display(Name = "Ім'я")]
    public string FirstName { get; set; } = "";

    [Display(Name = "По батькові")]
    public string? Patronymic { get; set; }

    [Required(ErrorMessage = "Оберіть комісію")]
    [Display(Name = "Циклова комісія")]
    public int? CommissionId { get; set; }

    [Required(ErrorMessage = "Оберіть посаду")]
    [Display(Name = "Посада")]
    public int? PositionId { get; set; }

    [Display(Name = "Кваліфікаційна категорія")]
    public string Category { get; set; } = "specialist";

    [Display(Name = "Ставка")]
    public decimal Rate { get; set; } = 1.00m;

    [Required(ErrorMessage = "Вкажіть дату прийняття")]
    [Display(Name = "Прийнятий на роботу")]
    public DateOnly? HiredOn { get; set; }

    [Display(Name = "Звільнений")]
    public DateOnly? DismissedOn { get; set; }

    [Display(Name = "Службова пошта")]
    [EmailAddress(ErrorMessage = "Неправильна адреса пошти")]
    public string? Email { get; set; }

    [Display(Name = "Телефон")]
    public string? Phone { get; set; }

    [Display(Name = "Кабінет")]
    public int? OfficeId { get; set; }

    public bool HasPhoto { get; set; }

    public IReadOnlyList<Lookup> Commissions { get; set; } = [];
    public IReadOnlyList<Lookup> Positions { get; set; } = [];
    public IReadOnlyList<Lookup> Rooms { get; set; } = [];

    public static readonly IReadOnlyList<SelectListItem> Categories =
    [
        new("спеціаліст", "specialist"),
        new("спеціаліст ІІ категорії", "second"),
        new("спеціаліст І категорії", "first"),
        new("спеціаліст вищої категорії", "higher")
    ];

    public static readonly IReadOnlyList<decimal> Rates = [0.25m, 0.50m, 0.75m, 1.00m, 1.25m, 1.50m];

    // Поля ПІБ навмисно передаються в БД без власної перевірки: правило «українські літери»
    // забезпечує домен person_name, і його відмову видно у формі.
    public TeacherInput ToInput() => new(LastName.Trim(), FirstName.Trim(),
        string.IsNullOrWhiteSpace(Patronymic) ? null : Patronymic.Trim(),
        CommissionId!.Value, PositionId!.Value, Category, Rate, HiredOn!.Value, DismissedOn,
        string.IsNullOrWhiteSpace(Email) ? null : Email.Trim().ToLowerInvariant(),
        PhoneFormat.Normalize(Phone), OfficeId);

    public static TeacherForm From(TeacherRow t) => new()
    {
        Id = t.Id, LastName = t.LastName, FirstName = t.FirstName, Patronymic = t.Patronymic,
        CommissionId = t.CommissionId, PositionId = t.PositionId, Category = t.Category, Rate = t.Rate,
        HiredOn = t.HiredOn, DismissedOn = t.DismissedOn, Email = t.Email, Phone = t.Phone, OfficeId = t.OfficeId,
        HasPhoto = t.HasPhoto
    };
}

/// <summary>Номер телефону: прибирає пробіли, дужки й дефіси (формат перевіряє домен phone_ua у БД).</summary>
public static class PhoneFormat
{
    public static string? Normalize(string? phone) =>
        string.IsNullOrWhiteSpace(phone) ? null : new string(phone.Where(c => char.IsDigit(c) || c == '+').ToArray());

    /// <summary>+380671234567 → +380 67 123 45 67</summary>
    public static string Display(string phone) =>
        phone.Length == 13 ? $"{phone[..4]} {phone[4..6]} {phone[6..9]} {phone[9..11]} {phone[11..]}" : phone;
}

public sealed class ClassroomIndexModel
{
    public IReadOnlyList<ClassroomRow> Rows { get; init; } = [];
    public IReadOnlyList<Lookup> RoomTypes { get; init; } = [];
    public int? RoomTypeId { get; init; }
    public string SemesterLabel { get; init; } = "";
}

public sealed class ClassroomForm
{
    public int? Id { get; set; }

    [Range(1, 9, ErrorMessage = "Корпус — від 1 до 9")]
    [Display(Name = "Корпус")]
    public int Building { get; set; } = 1;

    [Required(ErrorMessage = "Вкажіть номер")]
    [Display(Name = "Номер аудиторії")]
    public string RoomNo { get; set; } = "";

    [Required(ErrorMessage = "Оберіть тип")]
    [Display(Name = "Тип приміщення")]
    public int? RoomTypeId { get; set; }

    [Display(Name = "Місткість, місць")]
    public int Capacity { get; set; } = 30;

    [Display(Name = "Назва (необов'язково)")]
    public string? Title { get; set; }

    public IReadOnlyList<Lookup> RoomTypes { get; set; } = [];

    public ClassroomInput ToInput() => new(Building, RoomNo.Trim(), RoomTypeId!.Value, Capacity,
        string.IsNullOrWhiteSpace(Title) ? null : Title.Trim());

    public static ClassroomForm From(ClassroomRow r) => new()
    {
        Id = r.Id, Building = r.Building, RoomNo = r.RoomNo, RoomTypeId = r.RoomTypeId, Capacity = r.Capacity, Title = r.Title
    };
}

public sealed class DisciplineIndexModel
{
    public IReadOnlyList<DisciplineRow> Rows { get; init; } = [];
    public IReadOnlyList<Lookup> Commissions { get; init; } = [];
    public string? Search { get; init; }
    public int? CommissionId { get; init; }
}

public sealed class DisciplineForm
{
    public int? Id { get; set; }

    [Required(ErrorMessage = "Вкажіть назву")]
    [Display(Name = "Назва")]
    public string Name { get; set; } = "";

    [Display(Name = "Скорочення для розкладу")]
    public string? ShortName { get; set; }

    [Required(ErrorMessage = "Оберіть комісію")]
    [Display(Name = "Циклова комісія")]
    public int? CommissionId { get; set; }

    [Display(Name = "Профільне приміщення")]
    public int? ProfileRoomTypeId { get; set; }

    public IReadOnlyList<Lookup> Commissions { get; set; } = [];
    public IReadOnlyList<Lookup> RoomTypes { get; set; } = [];

    public DisciplineInput ToInput() => new(Name.Trim(), string.IsNullOrWhiteSpace(ShortName) ? null : ShortName.Trim(),
        CommissionId!.Value, ProfileRoomTypeId);

    public static DisciplineForm From(DisciplineRow d) => new()
    {
        Id = d.Id, Name = d.Name, ShortName = d.ShortName, CommissionId = d.CommissionId, ProfileRoomTypeId = d.ProfileRoomTypeId
    };
}

public sealed class GroupIndexModel
{
    public IReadOnlyList<GroupRow> Rows { get; init; } = [];
    public IReadOnlyList<AcademicYearRow> Years { get; init; } = [];
    public int? YearId { get; init; }
}

public sealed class GroupForm
{
    public int? Id { get; set; }
    public string? Code { get; set; }

    [Required(ErrorMessage = "Оберіть спеціальність")]
    [Display(Name = "Спеціальність")]
    public int? SpecialtyId { get; set; }

    [Display(Name = "Рік набору")]
    public int AdmissionYear { get; set; } = Infrastructure.Kyiv.Today.Year;

    [Display(Name = "Номер групи в наборі")]
    public int GroupNo { get; set; } = 1;

    [Display(Name = "Тривалість навчання, років")]
    public int StudyYears { get; set; } = 4;

    [Display(Name = "Студентів у групі")]
    public int StudentsCount { get; set; } = 25;

    [Display(Name = "Підгрупа 1")]
    public int? Subgroup1 { get; set; }

    [Display(Name = "Підгрупа 2")]
    public int? Subgroup2 { get; set; }

    [Display(Name = "Куратор")]
    public int? CuratorTeacherId { get; set; }

    public IReadOnlyList<Lookup> Specialties { get; set; } = [];
    public IReadOnlyList<Lookup> Teachers { get; set; } = [];

    public GroupInput ToInput() => new(SpecialtyId!.Value, AdmissionYear, GroupNo, StudyYears, StudentsCount,
        Subgroup1, Subgroup2, CuratorTeacherId);

    public static GroupForm From(GroupRow g) => new()
    {
        Id = g.GroupId, Code = g.GroupCode, SpecialtyId = g.SpecialtyId, AdmissionYear = g.AdmissionYear, GroupNo = g.GroupNo,
        StudyYears = g.StudyYears, StudentsCount = g.StudentsCount, Subgroup1 = g.Subgroup1, Subgroup2 = g.Subgroup2,
        CuratorTeacherId = g.CuratorTeacherId
    };
}

public sealed class WorkloadPageModel
{
    public IReadOnlyList<SemesterRow> Semesters { get; init; } = [];
    public int SemesterId { get; init; }
    public IReadOnlyList<Lookup> Groups { get; init; } = [];
    public int? GroupId { get; init; }
    public IReadOnlyList<CurriculumRow> Curriculum { get; init; } = [];
    public IReadOnlyList<AssignmentRow> Assignments { get; init; } = [];
    public IReadOnlyList<TeacherOption> Teachers { get; init; } = [];
    public bool CanEdit { get; init; }

    public IEnumerable<AssignmentRow> AssignmentsOf(int curriculumItemId) =>
        Assignments.Where(a => a.CurriculumItemId == curriculumItemId);

    /// <summary>Нерозподілені години рядка плану для підгрупи (або всієї групи).</summary>
    public int Remaining(CurriculumRow row, int? subgroupNo) =>
        row.PlanHours - AssignmentsOf(row.CurriculumItemId).Where(a => a.SubgroupNo == subgroupNo).Sum(a => a.Hours);
}

public sealed class TeacherLoadPageModel
{
    public IReadOnlyList<AcademicYearRow> Years { get; init; } = [];
    public int YearId { get; init; }
    public IReadOnlyList<Lookup> Commissions { get; init; } = [];
    public int? CommissionId { get; init; }
    public IReadOnlyList<TeacherLoadRow> Rows { get; init; } = [];
}

public sealed class TimetablePageModel
{
    public IReadOnlyList<SemesterRow> Semesters { get; init; } = [];
    public int SemesterId { get; init; }
    public GridMode Mode { get; init; }
    public IReadOnlyList<GridMode> Modes { get; init; } = [];
    public IReadOnlyList<Lookup> Entities { get; init; } = [];
    public int? EntityId { get; init; }
    public IReadOnlyList<PairSlotRow> Pairs { get; init; } = [];
    public IReadOnlyList<int> Days { get; init; } = [];
    public IReadOnlyList<SlotView> Slots { get; init; } = [];
    public IReadOnlyList<AssignmentRow> OpenWorkload { get; init; } = [];
    public bool CanEdit { get; init; }
    public ConflictReport? Conflict { get; init; }

    public IEnumerable<SlotView> At(int day, int pair) => Slots.Where(s => s.DayOfWeek == day && s.PairNo == pair);

    public bool IsConflict(int slotId) => Conflict?.Conflicts.Any(c => c.SlotId == slotId) == true;

    public static readonly string[] DayNames = ["", "Понеділок", "Вівторок", "Середа", "Четвер", "П'ятниця", "Субота"];
}

/// <summary>Відмова БД при постановці заняття (передається через TempData у JSON).</summary>
public sealed class ConflictReport
{
    public string Message { get; set; } = "";
    public string Code { get; set; } = "";
    public string Candidate { get; set; } = "";
    public List<SlotConflict> Conflicts { get; set; } = [];
}

public sealed class AnalysisPageModel
{
    public bool Available { get; init; }
    public IReadOnlyList<PerfRun> Runs { get; init; } = [];
    public PerfRun? Run { get; init; }
    public IReadOnlyList<PerfVariant> Variants { get; init; } = [];
    public IReadOnlyList<PlanCacheSnapshot> PlanCache { get; init; } = [];

    public IEnumerable<IGrouping<string, PerfVariant>> Queries => Variants.GroupBy(v => v.QueryCode);
}

public sealed class DashboardModel
{
    public DashboardStats? Stats { get; init; }
    public int SemesterId { get; init; }
    public bool IsAdmin { get; init; }

    public DateTime Now { get; init; }
    public DateOnly Today => DateOnly.FromDateTime(Now);
    public StudyWeekInfo? Week { get; init; }
    public SemesterProgressRow? Progress { get; init; }
    public IReadOnlyList<PairLoadRow> TodayPairs { get; init; } = [];
    public IReadOnlyList<LessonView> TodayEvents { get; init; } = [];
    public int TodayEventsTotal { get; init; }
    public IReadOnlyList<TeacherLoadRow> TopLoad { get; init; } = [];
    public IReadOnlyList<RoomHeatCell> RoomHeat { get; init; } = [];

    public int HeatAt(int day, int pair) => RoomHeat.FirstOrDefault(c => c.DayOfWeek == day && c.PairNo == pair)?.Busy ?? 0;

    /// <summary>Дні для карти: Пн–Пт, субота — лише якщо в неї є заняття.</summary>
    public IEnumerable<int> HeatDays => Enumerable.Range(1, RoomHeat.Any(c => c.DayOfWeek == 6) ? 6 : 5);
    public IReadOnlyList<ChangeLogRow> RecentChanges { get; init; } = [];

    public int TodayTotal => TodayPairs.Sum(p => p.Total);
    public int TodayMax => Math.Max(1, TodayPairs.Count == 0 ? 1 : TodayPairs.Max(p => p.Total));

    public string Greeting => Now.Hour switch
    {
        < 5 => "Доброї ночі",
        < 12 => "Доброго ранку",
        < 18 => "Добрий день",
        _ => "Добрий вечір"
    };

    public static readonly string[] Months =
        ["січня", "лютого", "березня", "квітня", "травня", "червня", "липня", "серпня", "вересня", "жовтня", "листопада", "грудня"];

    public string DateLabel => $"{WeekView.DayNames[(int)Today.DayOfWeek]}, {Today.Day} {Months[Today.Month - 1]}";

    /// <summary>Частка семестру, що минула (за календарними днями), 0…1.</summary>
    public double SemesterShare => Progress is null
        ? 0
        : Math.Clamp((Today.DayNumber - Progress.StartsOn.DayNumber) / (double)Math.Max(1, Progress.EndsOn.DayNumber - Progress.StartsOn.DayNumber), 0, 1);
}
