using System.Security.Cryptography;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

/// <summary>Журнал занять диспетчера: проведено, скасовано, заміни — за день для групи чи викладача.</summary>
[Authorize(Policy = Policies.EditSchedule)]
public sealed class JournalController(IUnitOfWork uow) : AppController(uow)
{
    public async Task<IActionResult> Index(DateOnly? date, GridMode mode = GridMode.Group, int? id = null)
    {
        var today = Kyiv.Today;
        var day = date ?? today;
        if (day.DayOfWeek == DayOfWeek.Sunday)
        {
            day = day.AddDays(1);
        }
        if (mode == GridMode.Classroom)
        {
            mode = GridMode.Group;
        }

        var semesterId = await Uow.Calendar.GetSemesterIdForDateAsync(day) ?? 0;
        IReadOnlyList<Lookup> entities = mode == GridMode.Teacher
            ? await Uow.Schedule.TeachersInSemesterAsync(semesterId)
            : await Uow.Groups.OptionsForSemesterAsync(semesterId);
        var entityId = id is not null && entities.Any(e => e.Id == id) ? id : entities.FirstOrDefault()?.Id;

        IReadOnlyList<LessonView> lessons = entityId is null ? []
            : mode == GridMode.Teacher
                ? await Uow.Journal.TeacherDayAsync(day, entityId.Value, semesterId)
                : await Uow.Journal.GroupDayAsync(day, entityId.Value, semesterId);

        return View(new JournalPageModel
        {
            Date = day,
            Today = today,
            Mode = mode,
            Entities = entities,
            EntityId = entityId,
            Lessons = lessons,
            Week = await Uow.Calendar.GetWeekAsync(day)
        });
    }

    /// <summary>Причина зберігається лише для скасування (інакше null — так вимагає CHECK у БД).</summary>
    internal static string? CancelReason(string status, string? reason) =>
        status == LessonStatuses.Cancelled && !string.IsNullOrWhiteSpace(reason) ? reason.Trim() : null;

    /// <summary>Хто може замінити викладача (fn_substitute_candidates), JSON для форми заміни.</summary>
    [HttpGet]
    public async Task<IActionResult> Candidates(long id) => Json(await Uow.Journal.CandidatesAsync(id));

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SetStatus(long lessonId, string status, int? substituteId, DateOnly date, GridMode mode, int? id,
                                               string? reason = null)
    {
        var message = status switch
        {
            LessonStatuses.Conducted => "Заняття позначено проведеним.",
            LessonStatuses.Cancelled => "Заняття скасовано.",
            LessonStatuses.Replaced => "Заміну призначено.",
            LessonStatuses.Planned => "Статус скинуто на «заплановано».",
            _ => null
        };
        if (message is null)
        {
            return BadRequest();
        }
        // Дата, звільнення викладача, зайнятість замінювача — перевіряє тригер БД (TT040–TT042)
        await TryChangeAsync(() => Uow.Journal.SetStatusAsync(lessonId, status,
                                                              status == LessonStatuses.Replaced ? substituteId : null,
                                                              CancelReason(status, reason)),
                             message);
        return RedirectToAction(nameof(Index), new { date = WeekView.Iso(date), mode, id });
    }
}

/// <summary>
/// «Мій кабінет» викладача: власний розклад на тиждень, деталізація навантаження і статус
/// власних занять. Ідентичність викладача визначає БД (fn_app_teacher_id), а не параметри запиту.
/// </summary>
[Authorize(Policy = Policies.Teacher)]
public sealed class CabinetController(IUnitOfWork uow) : AppController(uow)
{
    public async Task<IActionResult> Index(DateOnly? week)
    {
        var today = Kyiv.Today;
        var monday = WeekView.MondayOf(week ?? today);

        var semesters = await Uow.Calendar.GetSemestersAsync();
        var semesterId = await Uow.Calendar.GetSemesterIdForDateAsync(monday);
        var semester = semesters.FirstOrDefault(s => s.Id == semesterId);
        var yearId = semester?.AcademicYearId ?? await Uow.Calendar.GetCurrentAcademicYearIdAsync() ?? 0;
        var load = await Uow.Cabinet.LoadAsync();
        var me = await Uow.Cabinet.MeAsync();

        return View(new CabinetPageModel
        {
            Teacher = me,
            Contacts = await Uow.People.MyTeacherContactsAsync(),
            Week = new WeekView
            {
                Monday = monday,
                Today = today,
                Pairs = await Uow.Calendar.GetPairsAsync(),
                Lessons = await Uow.Cabinet.WeekAsync(monday, monday.AddDays(5), semesterId ?? 0),
                Week = await Uow.Calendar.GetWeekAsync(monday),
                TeacherPerspective = true,
                MeTeacherId = me?.Id,
                IcsAction = nameof(Ics)
            },
            Load = load.FirstOrDefault(l => l.AcademicYearId == yearId),
            EditFrom = await Uow.Cabinet.EditFromAsync(),
            AcademicYear = semester?.AcademicYear,
            Workload = await Uow.Cabinet.WorkloadAsync(yearId)
        });
    }

    /// <summary>Тиждень власних занять і замін у форматі iCalendar (.ics) — для імпорту в календар.</summary>
    public async Task<IActionResult> Ics(DateOnly? week)
    {
        var monday = WeekView.MondayOf(week ?? Kyiv.Today);
        var semesterId = await Uow.Calendar.GetSemesterIdForDateAsync(monday);
        var me = await Uow.Cabinet.MeAsync();
        var lessons = await Uow.Cabinet.WeekAsync(monday, monday.AddDays(5), semesterId ?? 0);
        var name = $"Розклад: {me?.ShortName ?? User.Identity?.Name} ({monday:dd.MM}–{monday.AddDays(5):dd.MM.yyyy})";
        return File(ICalendar.Build(name, lessons, teacherPerspective: true, me?.Id),
                    "text/calendar; charset=utf-8", $"rozklad-{WeekView.Iso(monday)}.ics");
    }

    /// <summary>
    /// «Проведено» / «Скасовано» для власного заняття. Межі перевіряє БД: UPDATE лише колонки
    /// status (колонкові права tt_teacher) і лише власних занять (політика RLS).
    /// </summary>
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SetStatus(long lessonId, string status, DateOnly week, string? reason = null)
    {
        if (status is not (LessonStatuses.Conducted or LessonStatuses.Cancelled))
        {
            return BadRequest();
        }
        try
        {
            var changed = await Uow.Cabinet.SetOwnStatusAsync(lessonId, status, JournalController.CancelReason(status, reason));
            if (changed == 0)
            {
                TempData.Error("Це заняття не ваше, передане на заміну або журнал за цю дату вже закрито — змінити статус не можна.",
                               "RLS · p_occurrence_teacher_own (0 рядків)");
            }
            else
            {
                await Uow.CommitAsync();
                TempData.Success(status == LessonStatuses.Conducted ? "Заняття позначено проведеним." : "Заняття скасовано.");
            }
        }
        catch (DbRuleException e)
        {
            TempData.Error(e.Message, e.TechnicalCode);
        }
        return RedirectToAction(nameof(Index), new { week = WeekView.Iso(week) });
    }
}

/// <summary>Розклад групи студента і дисципліни з викладачами — лише читання (tt_student).</summary>
[Authorize(Policy = Policies.Student)]
public sealed class StudentController(IUnitOfWork uow) : AppController(uow)
{
    public async Task<IActionResult> Index(DateOnly? week)
    {
        var today = Kyiv.Today;
        var monday = WeekView.MondayOf(week ?? today);
        var semesters = await Uow.Calendar.GetSemestersAsync();
        var semesterId = await Uow.Calendar.GetSemesterIdForDateAsync(monday) ?? 0;

        return View(new StudentPageModel
        {
            Group = await Uow.Student.MyGroupAsync(monday),
            Me = await Uow.People.MyStudentAsync(),
            Classmates = await Uow.People.ClassmatesAsync(),
            Week = new WeekView
            {
                Monday = monday,
                Today = today,
                Pairs = await Uow.Calendar.GetPairsAsync(),
                Lessons = await Uow.Student.WeekAsync(monday, monday.AddDays(5), semesterId),
                Week = await Uow.Calendar.GetWeekAsync(monday),
                IcsAction = nameof(Ics)
            },
            Disciplines = await Uow.Student.DisciplinesAsync(semesterId),
            SemesterLabel = semesters.FirstOrDefault(s => s.Id == semesterId)?.Label
        });
    }

    /// <summary>Тиждень занять групи у форматі iCalendar (.ics) — для імпорту в календар.</summary>
    public async Task<IActionResult> Ics(DateOnly? week)
    {
        var monday = WeekView.MondayOf(week ?? Kyiv.Today);
        var semesterId = await Uow.Calendar.GetSemesterIdForDateAsync(monday) ?? 0;
        var group = await Uow.Student.MyGroupAsync(monday);
        var lessons = await Uow.Student.WeekAsync(monday, monday.AddDays(5), semesterId);
        var name = $"Розклад групи {group?.GroupCode} ({monday:dd.MM}–{monday.AddDays(5):dd.MM.yyyy})";
        return File(ICalendar.Build(name, lessons, teacherPerspective: false, meTeacherId: null),
                    "text/calendar; charset=utf-8", $"rozklad-{group?.GroupCode ?? "grupa"}-{WeekView.Iso(monday)}.ics");
    }
}

/// <summary>Облікові записи: створення, роль і прив'язка, блокування, скидання пароля.</summary>
[Authorize(Policy = Policies.Admin)]
public sealed class UsersController(IUnitOfWork uow) : AppController(uow)
{
    private const string PasswordAlphabet = "abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";

    public async Task<IActionResult> Index() =>
        View(new UsersPageModel { Rows = await Uow.Users.ListAsync(), CurrentUserId = User.AccountId() });

    [HttpGet]
    public async Task<IActionResult> Create() => View("Form", await FillAsync(new UserForm()));

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(UserForm form)
    {
        form.Id = null;
        if (string.IsNullOrWhiteSpace(form.Password))
        {
            ModelState.AddModelError(nameof(UserForm.Password), "Вкажіть пароль або згенеруйте його");
        }
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Users.CreateAsync(form.ToInput()),
                                                     $"Обліковий запис «{form.Login}» створено."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpGet]
    public async Task<IActionResult> Edit(int id)
    {
        var account = await Uow.Users.GetAsync(id);
        return account is null ? NotFound() : View("Form", await FillAsync(UserForm.From(account, id == User.AccountId())));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(int id, UserForm form)
    {
        var account = await Uow.Users.GetAsync(id);
        if (account is null)
        {
            return NotFound();
        }
        form.Id = id;
        form.Login = account.Login;                     // логін не змінюється
        form.IsSelf = id == User.AccountId();
        ModelState.Remove(nameof(UserForm.Login));
        if (form.IsSelf && form.Role != AppRole.Admin)
        {
            ModelState.AddModelError(nameof(UserForm.Role),
                "Власну роль адміністратора змінити не можна — інакше ви втратите доступ до цієї сторінки.");
        }
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Users.UpdateAsync(id, form.ToInput()),
                                                     $"Обліковий запис «{account.Login}» збережено."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    /// <summary>Блокування діє одразу: cookie користувача звіряється з БД на кожному запиті.</summary>
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SetActive(int id, bool active)
    {
        if (id == User.AccountId())
        {
            TempData.Error("Власний обліковий запис заблокувати не можна.");
            return RedirectToAction(nameof(Index));
        }
        await TryChangeAsync(() => Uow.Users.SetActiveAsync(id, active),
                             active ? "Обліковий запис розблоковано."
                                    : "Обліковий запис заблоковано — користувача буде виведено із системи з наступним запитом.");
        return RedirectToAction(nameof(Index));
    }

    /// <summary>Швидке скидання пароля: випадковий пароль показується адміністратору один раз.</summary>
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> ResetPassword(int id)
    {
        var account = await Uow.Users.GetAsync(id);
        if (account is null)
        {
            return NotFound();
        }
        var password = RandomNumberGenerator.GetString(PasswordAlphabet, 12);
        if (await TryChangeAsync(() => Uow.Users.SetPasswordAsync(id, password),
                                 $"Пароль для «{account.Login}» скинуто. Передайте його користувачу — повторно він не показується."))
        {
            TempData.Secret(password);
        }
        return RedirectToAction(nameof(Index));
    }

    private async Task<UserForm> FillAsync(UserForm form)
    {
        var teachers = await Uow.Users.TeacherOptionsAsync();
        var groups = await Uow.Users.GroupOptionsAsync();
        // Поточна прив'язка може бути поза списком (звільнений викладач, випущена група) — не губимо її
        if (form.TeacherId is { } t && teachers.All(x => x.Id != t))
        {
            teachers = [new Lookup { Id = t, Name = "поточна прив'язка (не працює зараз)" }, .. teachers];
        }
        if (form.GroupId is { } g && groups.All(x => x.Id != g))
        {
            groups = [new Lookup { Id = g, Name = "поточна прив'язка (не навчається зараз)" }, .. groups];
        }
        form.Teachers = teachers;
        form.Groups = groups;
        return form;
    }
}

/// <summary>«Історія змін»: аудит навантаження, розкладу й журналу (тригери SECURITY DEFINER → change_log).</summary>
[Authorize(Policy = Policies.Admin)]
public sealed class HistoryController(IUnitOfWork uow) : AppController(uow)
{
    private const int PageSize = 50;

    public async Task<IActionResult> Index(string? table, string? op, string? user, bool app = true, long? before = null)
    {
        var filter = new ChangeLogFilter(
            HistoryPageModel.Tables.Any(t => t.Value == table) ? table : null,
            HistoryPageModel.Operations.Any(o => o.Value == op) ? op : null,
            string.IsNullOrWhiteSpace(user) ? null : user.Trim(),
            app);
        // На одну більше, ніж показуємо, — щоб знати, чи є старіші записи
        var rows = await Uow.History.PageAsync(filter, before, PageSize + 1);
        return View(new HistoryPageModel
        {
            Rows = rows.Take(PageSize).ToList(),
            Users = await Uow.History.UsersAsync(),
            Filter = filter,
            Before = before,
            NextBefore = rows.Count > PageSize ? rows[PageSize - 1].Id : null
        });
    }
}
