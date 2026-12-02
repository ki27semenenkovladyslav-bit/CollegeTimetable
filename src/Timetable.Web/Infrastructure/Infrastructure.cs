using System.Security.Claims;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ViewFeatures;
using Timetable.Data;
using Timetable.Domain;

namespace Timetable.Web.Infrastructure;

public static class Policies
{
    /// <summary>Розподіл навантаження і розклад: диспетчер або адміністратор.</summary>
    public const string EditSchedule = "EditSchedule";

    /// <summary>Довідники: лише адміністратор.</summary>
    public const string EditReference = "EditReference";
}

/// <summary>Налаштування сторінки «Аналіз запитів».</summary>
public sealed class PerfOptions
{
    /// <summary>Каталог perf/queries (відносно кореня вмісту застосунку) — для показу тексту SQL.</summary>
    public string QueriesPath { get; set; } = "../../perf/queries";
}

/// <summary>Поточний користувач з cookie: логін і роль (для SET LOCAL ROLE і журналу змін).</summary>
public sealed class HttpAppSession(IHttpContextAccessor accessor) : IAppSession
{
    private ClaimsPrincipal? User => accessor.HttpContext?.User;

    public string? Login => User?.Identity?.IsAuthenticated == true ? User.Identity.Name : null;

    public AppRole Role => AppRoles.Parse(User?.FindFirst(ClaimTypes.Role)?.Value);
}

public static class UserExtensions
{
    public static AppRole AppRole(this ClaimsPrincipal user) => AppRoles.Parse(user.FindFirst(ClaimTypes.Role)?.Value);

    public static bool CanEditSchedule(this ClaimsPrincipal user) => user.AppRole() is Domain.AppRole.Dispatcher or Domain.AppRole.Admin;

    public static bool CanEditReference(this ClaimsPrincipal user) => user.AppRole() == Domain.AppRole.Admin;

    public static string DisplayName(this ClaimsPrincipal user) =>
        user.FindFirst(ClaimTypes.GivenName)?.Value ?? user.Identity?.Name ?? "";
}

/// <summary>Короткі повідомлення між запитами (Post/Redirect/Get).</summary>
public static class Flash
{
    public const string SuccessKey = "flash.success";
    public const string ErrorKey = "flash.error";
    public const string CodeKey = "flash.code";
    public const string WarningsKey = "flash.warnings";

    public static void Success(this ITempDataDictionary tempData, string message) => tempData[SuccessKey] = message;

    public static void Error(this ITempDataDictionary tempData, string message, string? code = null)
    {
        tempData[ErrorKey] = message;
        tempData[CodeKey] = code;
    }

    public static void Warnings(this ITempDataDictionary tempData, IEnumerable<string> warnings)
    {
        var list = warnings.Distinct().ToArray();
        if (list.Length > 0)
        {
            tempData[WarningsKey] = string.Join("\n", list);
        }
    }
}

/// <summary>Базовий контролер: Unit of Work і збереження з перекладом помилок БД.</summary>
public abstract class AppController(IUnitOfWork uow) : Controller
{
    protected IUnitOfWork Uow { get; } = uow;

    /// <summary>
    /// Виконує зміну і фіксує транзакцію. Відмову БД (CHECK, FK, EXCLUDE, тригер, відкладене
    /// обмеження під час COMMIT) показує у формі разом із кодом SQLSTATE та іменем правила.
    /// </summary>
    protected async Task<bool> TrySaveAsync(Func<Task> change, string successMessage)
    {
        try
        {
            await change();
            await Uow.CommitAsync();
            TempData.Warnings(Uow.Notices);
            TempData.Success(successMessage);
            return true;
        }
        catch (DbRuleException e)
        {
            ModelState.AddModelError(string.Empty, e.Message);
            ViewData["DbErrorCode"] = e.TechnicalCode;
            return false;
        }
    }

    /// <summary>Варіант для дій без форми (видалення, призначення): результат — у Flash.</summary>
    protected async Task<bool> TryChangeAsync(Func<Task> change, string successMessage)
    {
        try
        {
            await change();
            await Uow.CommitAsync();
            TempData.Warnings(Uow.Notices);
            TempData.Success(successMessage);
            return true;
        }
        catch (DbRuleException e)
        {
            TempData.Error(e.Message, e.TechnicalCode);
            return false;
        }
    }
}
