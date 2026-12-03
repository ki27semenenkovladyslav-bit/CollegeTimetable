using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Options;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

/// <summary>Розподіл педнавантаження і норми викладачів — диспетчер і адміністратор.</summary>
[Authorize(Policy = Policies.EditSchedule)]
public sealed class WorkloadController(IUnitOfWork uow) : AppController(uow)
{
    /// <summary>Розподіл педнавантаження: план групи на семестр і закріплення викладачів.</summary>
    public async Task<IActionResult> Index(int? semester, int? group)
    {
        var semesters = await Uow.Calendar.GetSemestersAsync();
        var semesterId = semester ?? await Uow.Calendar.GetCurrentSemesterIdAsync() ?? semesters.FirstOrDefault()?.Id ?? 0;
        IReadOnlyList<Lookup> groups = semesterId == 0 ? [] : await Uow.Groups.OptionsForSemesterAsync(semesterId);
        var groupId = group is not null && groups.Any(g => g.Id == group) ? group : groups.FirstOrDefault()?.Id;

        return View(new WorkloadPageModel
        {
            Semesters = semesters,
            SemesterId = semesterId,
            Groups = groups,
            GroupId = groupId,
            Curriculum = groupId is null ? [] : await Uow.Workload.CurriculumAsync(semesterId, groupId.Value),
            Assignments = groupId is null ? [] : await Uow.Workload.AssignmentsAsync(semesterId, groupId.Value),
            Teachers = await Uow.Workload.TeacherOptionsAsync(semesterId),
            CanEdit = true
        });
    }

    [Authorize(Policy = Policies.EditSchedule)]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Assign(int semester, int group, int curriculumItemId, int? subgroupNo, int teacherId, int hours)
    {
        // Перевірки (план, підгрупи, період роботи, межа 1080 год) — у тригері БД;
        // перевищення норми ставки приходить як WARNING і показується жовтим.
        await TryChangeAsync(() => Uow.Workload.AssignAsync(curriculumItemId, subgroupNo, teacherId, hours),
                             "Навантаження закріплено.");
        return RedirectToAction(nameof(Index), new { semester, group });
    }

    [Authorize(Policy = Policies.EditSchedule)]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Unassign(int semester, int group, int workloadId)
    {
        await TryChangeAsync(() => Uow.Workload.DeleteAsync(workloadId), "Закріплення скасовано.");
        return RedirectToAction(nameof(Index), new { semester, group });
    }

    /// <summary>Річне навантаження викладачів: норма, розподілено, у розкладі, проведено.</summary>
    public async Task<IActionResult> Teachers(int? year, int? commission)
    {
        var years = await Uow.Calendar.GetAcademicYearsAsync();
        var yearId = year ?? await Uow.Calendar.GetCurrentAcademicYearIdAsync() ?? years.FirstOrDefault()?.Id ?? 0;
        return View(new TeacherLoadPageModel
        {
            Years = years,
            YearId = yearId,
            Commissions = await Uow.Lookups.CommissionsAsync(),
            CommissionId = commission,
            Rows = await Uow.Workload.TeacherLoadsAsync(yearId, commission)
        });
    }
}

/// <summary>
/// Загальна сітка розкладу: переглядач — лише групи й аудиторії (без прив'язки до конкретної особи);
/// диспетчер і адміністратор — також викладачі та редагування.
/// </summary>
[Authorize(Policy = Policies.ViewTimetable)]
public sealed class TimetableController(IUnitOfWork uow) : AppController(uow)
{
    private const string ConflictKey = "timetable.conflict";

    public async Task<IActionResult> Index(int? semester, GridMode mode = GridMode.Group, int? id = null)
    {
        var semesters = await Uow.Calendar.GetSemestersAsync();
        var semesterId = semester ?? await Uow.Calendar.GetCurrentSemesterIdAsync() ?? semesters.FirstOrDefault()?.Id ?? 0;
        IReadOnlyList<GridMode> modes = User.CanEditSchedule()
            ? [GridMode.Group, GridMode.Teacher, GridMode.Classroom]
            : [GridMode.Group, GridMode.Classroom];
        if (!modes.Contains(mode))
        {
            mode = GridMode.Group;
        }

        IReadOnlyList<Lookup> entities = mode switch
        {
            GridMode.Teacher => await Uow.Schedule.TeachersInSemesterAsync(semesterId),
            GridMode.Classroom => await Uow.Schedule.ClassroomsAsync(),
            _ => await Uow.Groups.OptionsForSemesterAsync(semesterId)
        };
        var entityId = id is not null && entities.Any(e => e.Id == id) ? id : entities.FirstOrDefault()?.Id;
        IReadOnlyList<SlotView> slots = entityId is null ? [] : await Uow.Schedule.GridAsync(semesterId, mode, entityId.Value);
        var canEdit = User.CanEditSchedule();

        ConflictReport? conflict = null;
        if (TempData[ConflictKey] is string json)
        {
            conflict = JsonSerializer.Deserialize<ConflictReport>(json);
        }

        var days = Enumerable.Range(1, 5).ToList();
        if (slots.Any(s => s.DayOfWeek == 6))
        {
            days.Add(6);
        }

        return View(new TimetablePageModel
        {
            Semesters = semesters,
            SemesterId = semesterId,
            Mode = mode,
            Modes = modes,
            Entities = entities,
            EntityId = entityId,
            Pairs = await Uow.Calendar.GetPairsAsync(),
            Days = days,
            Slots = slots,
            OpenWorkload = canEdit && mode == GridMode.Group && entityId is not null
                ? await Uow.Schedule.OpenWorkloadAsync(semesterId, entityId.Value)
                : [],
            CanEdit = canEdit,
            Conflict = conflict
        });
    }

    /// <summary>Вільні придатні аудиторії для форми постановки заняття (JSON).</summary>
    [Authorize(Policy = Policies.EditSchedule)]
    [HttpGet]
    public async Task<IActionResult> Rooms(int workloadId, int day, int pair, WeekKind weeks) =>
        Json(await Uow.Schedule.FreeRoomsAsync(workloadId, day, pair, weeks));

    [Authorize(Policy = Policies.EditSchedule)]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> AddSlot(int semester, int group, int workloadId, int day, int pair, WeekKind weeks, int classroomId)
    {
        var candidate = new NewSlot(workloadId, day, pair, weeks, classroomId);
        var result = await Uow.Schedule.AddSlotAsync(candidate);
        if (result.Success)
        {
            await Uow.CommitAsync();
            TempData.Warnings(Uow.Notices);
            TempData.Success("Заняття поставлено в розклад. Не забудьте згенерувати журнал занять для нових слотів.");
        }
        else
        {
            // Відмову БД (23P01 EXCLUDE або тригер) і перелік конфліктних слотів показуємо на сітці
            TempData[ConflictKey] = JsonSerializer.Serialize(new ConflictReport
            {
                Message = result.Error!.Message,
                Code = result.Error.TechnicalCode,
                Candidate = $"{TimetablePageModel.DayNames[day]}, {pair}-а пара, {weeks.ToDisplayName()}",
                Conflicts = result.Conflicts.ToList()
            });
        }
        return RedirectToAction(nameof(Index), new { semester, mode = GridMode.Group, id = group });
    }

    [Authorize(Policy = Policies.EditSchedule)]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteSlot(int semester, GridMode mode, int id, int slotId)
    {
        await TryChangeAsync(() => Uow.Schedule.DeleteSlotAsync(slotId), "Заняття прибрано з розкладу.");
        return RedirectToAction(nameof(Index), new { semester, mode, id });
    }

    [Authorize(Policy = Policies.EditSchedule)]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Generate(int semester, GridMode mode, int? id)
    {
        long created = 0;
        await TryChangeAsync(async () => created = await Uow.Schedule.GenerateOccurrencesAsync(semester),
                             "Журнал занять оновлено.");
        if (created > 0)
        {
            TempData.Success($"Журнал занять оновлено: додано {created} занять.");
        }
        return RedirectToAction(nameof(Index), new { semester, mode, id });
    }
}

/// <summary>Результати лабораторії оптимізації — лише адміністратор (у БД: права на схему perf).</summary>
[Authorize(Policy = Policies.Admin)]
public sealed partial class AnalysisController(IUnitOfWork uow, IWebHostEnvironment env, IOptions<PerfOptions> options)
    : AppController(uow)
{
    public async Task<IActionResult> Index(long? run)
    {
        if (!await Uow.Perf.IsAvailableAsync())
        {
            return View(new AnalysisPageModel { Available = false });
        }
        var runs = await Uow.Perf.RunsAsync();
        var selected = runs.FirstOrDefault(r => r.Id == run) ?? runs.FirstOrDefault();
        return View(new AnalysisPageModel
        {
            Available = true,
            Runs = runs,
            Run = selected,
            Variants = selected is null ? [] : await Uow.Perf.SummaryAsync(selected.Id),
            PlanCache = await Uow.Perf.PlanCacheAsync()
        });
    }

    /// <summary>Збережений план (EXPLAIN … FORMAT JSON) і текст SQL варіанта.</summary>
    [HttpGet]
    public async Task<IActionResult> Plan(long run, string query, string variant)
    {
        if (!SafeName().IsMatch(query) || !SafeName().IsMatch(variant))
        {
            return BadRequest();
        }
        var plan = await Uow.Perf.PlanAsync(run, query, variant);
        if (plan is null)
        {
            return NotFound();
        }

        string? sql = null;
        var root = Path.GetFullPath(Path.Combine(env.ContentRootPath, options.Value.QueriesPath));
        var file = Path.GetFullPath(Path.Combine(root, query, variant + ".sql"));
        if (file.StartsWith(root, StringComparison.OrdinalIgnoreCase) && System.IO.File.Exists(file))
        {
            sql = await System.IO.File.ReadAllTextAsync(file);
        }

        // План — готовий JSON із БД (jsonb::text): віддаємо як є, без повторного розбору. Дерево плану
        // з 14 таблицями глибше за ліміт вкладеності серіалізатора (32), тож JsonDocument → Json() падав.
        return Content($$"""{"plan":{{plan}},"sql":{{JsonSerializer.Serialize(sql)}}}""", "application/json; charset=utf-8");
    }

    [GeneratedRegex("^[a-z0-9_]+$")]
    private static partial Regex SafeName();
}
