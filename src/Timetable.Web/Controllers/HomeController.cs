using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

public sealed class HomeController(IUnitOfWork uow, UiData ui) : AppController(uow)
{
    /// <summary>
    /// Огляд дня й семестру для навчальної частини (навігація — у бічному меню); викладач, студент
    /// і переглядач одразу потрапляють на свою стартову сторінку.
    /// </summary>
    public async Task<IActionResult> Index()
    {
        var role = User.AppRole();
        if (!role.IsStaff())
        {
            var (action, controller) = Landing.For(role);
            return RedirectToAction(action, controller);
        }

        var now = Kyiv.Now;
        var today = DateOnly.FromDateTime(now);
        var semesterId = await ui.CurrentSemesterIdAsync() ?? 0;
        if (semesterId == 0)
        {
            return View(new DashboardModel { Now = now, IsAdmin = role == AppRole.Admin });
        }

        var stats = await Uow.Dashboard.StatsAsync(semesterId);
        var events = await Uow.Dashboard.TodayEventsAsync(semesterId, today, 8);
        var counters = await ui.CountersAsync();
        var yearId = await Uow.Calendar.GetCurrentAcademicYearIdAsync();
        return View(new DashboardModel
        {
            Stats = stats,
            SemesterId = semesterId,
            IsAdmin = role == AppRole.Admin,
            Now = now,
            Week = await ui.WeekAsync(),
            Progress = await Uow.Dashboard.ProgressAsync(semesterId),
            TodayPairs = await Uow.Dashboard.TodayByPairAsync(semesterId, today),
            TodayEvents = events,
            TodayEventsTotal = Math.Max(counters?.TodayEvents ?? 0, events.Count),
            TopLoad = yearId is null ? [] : await ui.TopLoadAsync(yearId.Value, 5),
            RoomHeat = await ui.RoomHeatAsync(semesterId),
            RecentChanges = role == AppRole.Admin
                ? await Uow.History.PageAsync(new ChangeLogFilter(null, null, null, true), null, 5)
                : []
        });
    }

    [AllowAnonymous]
    public IActionResult Error() => View();
}
