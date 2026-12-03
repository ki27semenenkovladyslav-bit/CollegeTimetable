using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Timetable.Data;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

/// <summary>Довідник — лише для адміністратора (перегляд і зміни).</summary>
[Authorize(Policy = Policies.Admin)]
public sealed class TeachersController(IUnitOfWork uow) : AppController(uow)
{
    private const int PageSize = 50;

    public async Task<IActionResult> Index(string? q, int? commission, bool active = true, int page = 1)
    {
        var search = string.IsNullOrWhiteSpace(q) ? null : q.Trim();
        var total = await Uow.Teachers.CountAsync(search, commission, active);
        var paging = new PageInfo { Page = Math.Max(1, page), PageSize = PageSize, Total = total };
        return View(new TeacherIndexModel
        {
            Rows = await Uow.Teachers.ListAsync(search, commission, active, paging.Offset, PageSize),
            Commissions = await Uow.Lookups.CommissionsAsync(),
            Search = search,
            CommissionId = commission,
            ActiveOnly = active,
            Paging = paging
        });
    }

    [HttpGet]
    public async Task<IActionResult> Create() =>
        View("Form", await FillAsync(new TeacherForm { HiredOn = Kyiv.Today }));

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(TeacherForm form)
    {
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Teachers.CreateAsync(form.ToInput()), $"Викладача {form.LastName} додано."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpGet]
    public async Task<IActionResult> Edit(int id)
    {
        var teacher = await Uow.Teachers.GetAsync(id);
        return teacher is null ? NotFound() : View("Form", await FillAsync(TeacherForm.From(teacher)));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(int id, TeacherForm form)
    {
        form.Id = id;
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Teachers.UpdateAsync(id, form.ToInput()), "Зміни збережено."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Delete(int id)
    {
        await TryChangeAsync(() => Uow.Teachers.DeleteAsync(id), "Викладача видалено.");
        return RedirectToAction(nameof(Index));
    }

    private async Task<TeacherForm> FillAsync(TeacherForm form)
    {
        form.Commissions = await Uow.Lookups.CommissionsAsync();
        form.Positions = await Uow.Lookups.PositionsAsync();
        form.Rooms = await Uow.Lookups.RoomsAsync();
        return form;
    }
}

/// <summary>Довідник — лише для адміністратора (перегляд і зміни).</summary>
[Authorize(Policy = Policies.Admin)]
public sealed class ClassroomsController(IUnitOfWork uow) : AppController(uow)
{
    public async Task<IActionResult> Index(int? type)
    {
        var semesterId = await Uow.Calendar.GetCurrentSemesterIdAsync();
        var semesters = await Uow.Calendar.GetSemestersAsync();
        return View(new ClassroomIndexModel
        {
            Rows = await Uow.Classrooms.ListAsync(type, semesterId),
            RoomTypes = await Uow.Lookups.RoomTypesAsync(),
            RoomTypeId = type,
            SemesterLabel = semesters.FirstOrDefault(s => s.Id == semesterId)?.Label ?? ""
        });
    }

    [HttpGet]
    public async Task<IActionResult> Create() => View("Form", await FillAsync(new ClassroomForm()));

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(ClassroomForm form)
    {
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Classrooms.CreateAsync(form.ToInput()), "Аудиторію додано."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpGet]
    public async Task<IActionResult> Edit(int id)
    {
        var room = await Uow.Classrooms.GetAsync(id);
        return room is null ? NotFound() : View("Form", await FillAsync(ClassroomForm.From(room)));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(int id, ClassroomForm form)
    {
        form.Id = id;
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Classrooms.UpdateAsync(id, form.ToInput()), "Зміни збережено."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Delete(int id)
    {
        await TryChangeAsync(() => Uow.Classrooms.DeleteAsync(id), "Аудиторію видалено.");
        return RedirectToAction(nameof(Index));
    }

    private async Task<ClassroomForm> FillAsync(ClassroomForm form)
    {
        form.RoomTypes = await Uow.Lookups.RoomTypesAsync();
        return form;
    }
}

/// <summary>Довідник — лише для адміністратора (перегляд і зміни).</summary>
[Authorize(Policy = Policies.Admin)]
public sealed class DisciplinesController(IUnitOfWork uow) : AppController(uow)
{
    public async Task<IActionResult> Index(string? q, int? commission)
    {
        var search = string.IsNullOrWhiteSpace(q) ? null : q.Trim();
        return View(new DisciplineIndexModel
        {
            Rows = await Uow.Disciplines.ListAsync(search, commission),
            Commissions = await Uow.Lookups.CommissionsAsync(),
            Search = search,
            CommissionId = commission
        });
    }

    [HttpGet]
    public async Task<IActionResult> Create() => View("Form", await FillAsync(new DisciplineForm()));

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(DisciplineForm form)
    {
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Disciplines.CreateAsync(form.ToInput()), "Дисципліну додано."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpGet]
    public async Task<IActionResult> Edit(int id)
    {
        var discipline = await Uow.Disciplines.GetAsync(id);
        return discipline is null ? NotFound() : View("Form", await FillAsync(DisciplineForm.From(discipline)));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(int id, DisciplineForm form)
    {
        form.Id = id;
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Disciplines.UpdateAsync(id, form.ToInput()), "Зміни збережено."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Delete(int id)
    {
        await TryChangeAsync(() => Uow.Disciplines.DeleteAsync(id), "Дисципліну видалено.");
        return RedirectToAction(nameof(Index));
    }

    private async Task<DisciplineForm> FillAsync(DisciplineForm form)
    {
        form.Commissions = await Uow.Lookups.CommissionsAsync();
        form.RoomTypes = await Uow.Lookups.RoomTypesAsync();
        return form;
    }
}

/// <summary>Довідник — лише для адміністратора (перегляд і зміни).</summary>
[Authorize(Policy = Policies.Admin)]
public sealed class GroupsController(IUnitOfWork uow) : AppController(uow)
{
    public async Task<IActionResult> Index(int? year)
    {
        var years = await Uow.Calendar.GetAcademicYearsAsync();
        var yearId = year ?? await Uow.Calendar.GetCurrentAcademicYearIdAsync();
        return View(new GroupIndexModel
        {
            Years = years,
            YearId = yearId,
            Rows = yearId is null ? [] : await Uow.Groups.ListAsync(yearId.Value)
        });
    }

    [HttpGet]
    public async Task<IActionResult> Create() => View("Form", await FillAsync(new GroupForm()));

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(GroupForm form)
    {
        // Сума підгруп перевіряється ВІДКЛАДЕНИМ тригером під час COMMIT — його відмову теж видно у формі
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Groups.CreateAsync(form.ToInput()), "Групу додано."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpGet]
    public async Task<IActionResult> Edit(int id)
    {
        var group = await Uow.Groups.GetAsync(id);
        return group is null ? NotFound() : View("Form", await FillAsync(GroupForm.From(group)));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(int id, GroupForm form)
    {
        form.Id = id;
        if (ModelState.IsValid && await TrySaveAsync(() => Uow.Groups.UpdateAsync(id, form.ToInput()), "Зміни збережено."))
        {
            return RedirectToAction(nameof(Index));
        }
        return View("Form", await FillAsync(form));
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Delete(int id)
    {
        await TryChangeAsync(() => Uow.Groups.DeleteAsync(id), "Групу видалено.");
        return RedirectToAction(nameof(Index));
    }

    private async Task<GroupForm> FillAsync(GroupForm form)
    {
        form.Specialties = await Uow.Lookups.SpecialtiesAsync();
        form.Teachers = await Uow.Lookups.ActiveTeachersAsync();
        return form;
    }
}
