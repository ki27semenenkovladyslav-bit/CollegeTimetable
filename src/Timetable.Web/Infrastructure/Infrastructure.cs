using System.Security.Claims;
using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.ViewFeatures;
using Timetable.Data;
using Timetable.Domain;

namespace Timetable.Web.Infrastructure;

/// <summary>
/// Політики авторизації. Кожна відповідає ролям застосунку; ті самі межі ще раз перевіряє БД
/// (SET LOCAL ROLE tt_&lt;роль&gt;, колонкові права, RLS журналу).
/// </summary>
public static class Policies
{
    /// <summary>Навантаження, редагування розкладу, журнал занять: диспетчер або адміністратор.</summary>
    public const string EditSchedule = "EditSchedule";

    /// <summary>Довідники, користувачі, аналіз запитів: лише адміністратор.</summary>
    public const string Admin = "Admin";

    /// <summary>Загальна сітка розкладу: переглядач, диспетчер, адміністратор.</summary>
    public const string ViewTimetable = "ViewTimetable";

    /// <summary>Кабінет викладача.</summary>
    public const string Teacher = "Teacher";

    /// <summary>Розклад групи студента.</summary>
    public const string Student = "Student";
}

/// <summary>Налаштування сторінки «Аналіз запитів».</summary>
public sealed class PerfOptions
{
    /// <summary>Каталог perf/queries (відносно кореня вмісту застосунку) — для показу тексту SQL.</summary>
    public string QueriesPath { get; set; } = "../../perf/queries";
}

/// <summary>
/// Швидкий демо-вхід. Вмикається явно: Demo:Enabled (appsettings.Development.json для dotnet run,
/// змінна Demo__Enabled у docker-compose.yml). Пароль демо-користувачів (TT_WEB_PASSWORD з .env) —
/// Demo:Password в appsettings.local.json або змінна Demo__Password; у браузер він не потрапляє —
/// сервер сам викликає fn_app_login, тож пароль, як і раніше, перевіряє БД.
/// </summary>
public sealed class DemoOptions
{
    public bool Enabled { get; set; }

    public string? Password { get; set; }

    public static readonly IReadOnlyList<DemoAccount> Accounts =
    [
        new("admin", "Адміністратор", "усі розділи й користувачі"),
        new("dispatcher", "Диспетчер", "навантаження, розклад, журнал"),
        new("teacher", "Викладач", "мій кабінет"),
        new("student", "Студент 4КІ1", "розклад групи"),
        new("viewer", "Переглядач", "публічний розклад")
    ];
}

public sealed record DemoAccount(string Login, string Label, string Hint);

/// <summary>Поточний користувач з cookie: логін і роль (для SET LOCAL ROLE і журналу змін).</summary>
public sealed class HttpAppSession(IHttpContextAccessor accessor) : IAppSession
{
    private ClaimsPrincipal? User => accessor.HttpContext?.User;

    public string? Login => User?.Identity?.IsAuthenticated == true ? User.Identity.Name : null;

    public AppRole Role => AppRoles.Parse(User?.FindFirst(ClaimTypes.Role)?.Value);
}

/// <summary>Claims облікового запису і перевірка cookie за станом у БД.</summary>
public static class AppClaims
{
    public const string TeacherId = "tt:teacher_id";
    public const string GroupId = "tt:group_id";

    public static ClaimsPrincipal CreatePrincipal(AppUserRow user)
    {
        var claims = new List<Claim>
        {
            new(ClaimTypes.NameIdentifier, user.Id.ToString()),
            new(ClaimTypes.Name, user.Login),
            new(ClaimTypes.GivenName, user.DisplayName),
            new(ClaimTypes.Role, user.Role)
        };
        if (user.TeacherId is { } teacherId)
        {
            claims.Add(new Claim(TeacherId, teacherId.ToString()));
        }
        if (user.GroupId is { } groupId)
        {
            claims.Add(new Claim(GroupId, groupId.ToString()));
        }
        return new ClaimsPrincipal(new ClaimsIdentity(claims, CookieAuthenticationDefaults.AuthenticationScheme));
    }

    private static bool Matches(ClaimsPrincipal principal, AppUserRow user) =>
        principal.FindFirst(ClaimTypes.Role)?.Value == user.Role
        && principal.FindFirst(ClaimTypes.GivenName)?.Value == user.DisplayName
        && principal.FindFirst(TeacherId)?.Value == user.TeacherId?.ToString()
        && principal.FindFirst(GroupId)?.Value == user.GroupId?.ToString();

    /// <summary>
    /// На кожному запиті звіряє cookie з обліковим записом у БД (fn_app_session): заблокований
    /// чи видалений користувач одразу втрачає сесію, а зміна ролі чи прив'язки діє з наступного
    /// запиту (меню й права оновлюються без повторного входу).
    /// </summary>
    public static async Task ValidateAsync(CookieValidatePrincipalContext context)
    {
        var login = context.Principal?.Identity?.Name;
        var directory = context.HttpContext.RequestServices.GetRequiredService<AccountDirectory>();
        var user = login is null ? null : await directory.FindActiveAsync(login, context.HttpContext.RequestAborted);
        if (user is null)
        {
            context.RejectPrincipal();
            await context.HttpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
            return;
        }
        if (!Matches(context.Principal!, user))
        {
            context.ReplacePrincipal(CreatePrincipal(user));
            context.ShouldRenew = true;
        }
    }
}

public static class UserExtensions
{
    public static AppRole AppRole(this ClaimsPrincipal user) => AppRoles.Parse(user.FindFirst(ClaimTypes.Role)?.Value);

    public static int? AccountId(this ClaimsPrincipal user) =>
        int.TryParse(user.FindFirst(ClaimTypes.NameIdentifier)?.Value, out var id) ? id : null;

    public static bool CanEditSchedule(this ClaimsPrincipal user) => user.AppRole().IsStaff();

    public static bool IsAdmin(this ClaimsPrincipal user) => user.AppRole() == Domain.AppRole.Admin;

    public static string DisplayName(this ClaimsPrincipal user) =>
        user.FindFirst(ClaimTypes.GivenName)?.Value ?? user.Identity?.Name ?? "";
}

/// <summary>Стартова сторінка ролі (після входу і з головної).</summary>
public static class Landing
{
    public static (string Action, string Controller) For(AppRole role) => role switch
    {
        AppRole.Teacher => ("Index", "Cabinet"),
        AppRole.Student => ("Index", "Student"),
        AppRole.Viewer => ("Index", "Timetable"),
        _ => ("Index", "Home")
    };
}

/// <summary>Короткі повідомлення між запитами (Post/Redirect/Get).</summary>
public static class Flash
{
    public const string SuccessKey = "flash.success";
    public const string ErrorKey = "flash.error";
    public const string CodeKey = "flash.code";
    public const string WarningsKey = "flash.warnings";
    public const string SecretKey = "flash.secret";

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

    /// <summary>Одноразовий показ секрету (новий пароль після скидання).</summary>
    public static void Secret(this ITempDataDictionary tempData, string value) => tempData[SecretKey] = value;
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
