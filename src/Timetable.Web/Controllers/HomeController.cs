using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Timetable.Data;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

public sealed class HomeController(IUnitOfWork uow) : AppController(uow)
{
    public async Task<IActionResult> Index()
    {
        var semesterId = await Uow.Calendar.GetCurrentSemesterIdAsync() ?? 0;
        var stats = semesterId == 0 ? null : await Uow.Dashboard.StatsAsync(semesterId);
        return View(new DashboardModel { Stats = stats, SemesterId = semesterId });
    }

    [AllowAnonymous]
    public IActionResult Error() => View();
}
