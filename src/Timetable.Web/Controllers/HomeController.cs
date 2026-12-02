using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

public sealed class HomeController(IUnitOfWork uow) : AppController(uow)
{
    /// <summary>
    /// Огляд семестру — для навчальної частини; викладач, студент і переглядач одразу
    /// потрапляють на свою стартову сторінку.
    /// </summary>
    public async Task<IActionResult> Index()
    {
        var role = User.AppRole();
        if (!role.IsStaff())
        {
            var (action, controller) = Landing.For(role);
            return RedirectToAction(action, controller);
        }

        var semesterId = await Uow.Calendar.GetCurrentSemesterIdAsync() ?? 0;
        var stats = semesterId == 0 ? null : await Uow.Dashboard.StatsAsync(semesterId);
        return View(new DashboardModel { Stats = stats, SemesterId = semesterId, IsAdmin = role == AppRole.Admin });
    }

    [AllowAnonymous]
    public IActionResult Error() => View();
}
