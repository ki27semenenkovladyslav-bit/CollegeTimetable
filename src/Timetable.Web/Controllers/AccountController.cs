using Microsoft.AspNetCore.Authentication;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Extensions.Options;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

public sealed class AccountController(IUnitOfWork uow, IOptions<DemoOptions> demo)
    : AppController(uow)
{
    [AllowAnonymous]
    [HttpGet]
    public IActionResult Login(string? returnUrl = null) =>
        User.Identity?.IsAuthenticated == true
            ? RedirectToLanding(User.AppRole())
            : View(Prepare(new LoginForm { ReturnUrl = returnUrl }));

    [AllowAnonymous]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Login(LoginForm form)
    {
        if (!ModelState.IsValid)
        {
            return View(Prepare(form));
        }

        // Пароль перевіряє БД (bcrypt у fn_app_login); застосунок хешу не бачить
        var user = await Uow.Users.LoginAsync(form.Login, form.Password);
        if (user is null)
        {
            ModelState.AddModelError(string.Empty, "Неправильний логін або пароль, або обліковий запис заблоковано.");
            return View(Prepare(form));
        }
        return await SignInAsync(user, form.ReturnUrl);
    }

    /// <summary>
    /// Швидкий демо-вхід в 1 клік (лише коли Demo:Enabled). Пароль бере сервер із конфігурації
    /// (Demo:Password) і, як завжди, передає на перевірку в БД — у браузер він не потрапляє.
    /// </summary>
    [AllowAnonymous]
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Demo(string login, string? returnUrl)
    {
        if (!demo.Value.Enabled)
        {
            return NotFound();
        }
        if (DemoOptions.Accounts.All(a => a.Login != login))
        {
            return BadRequest();
        }

        var form = Prepare(new LoginForm { Login = login, ReturnUrl = returnUrl });
        if (string.IsNullOrEmpty(demo.Value.Password))
        {
            ModelState.AddModelError(string.Empty,
                "Логін підставлено — введіть пароль (TT_WEB_PASSWORD з .env). Для входу в 1 клік задайте " +
                "Demo:Password у src/Timetable.Web/appsettings.local.json (у Docker — TT_WEB_PASSWORD у .env).");
            return View(nameof(Login), form);
        }

        var user = await Uow.Users.LoginAsync(login, demo.Value.Password);
        if (user is null)
        {
            ModelState.AddModelError(string.Empty,
                $"Демо-користувача «{login}» немає, його заблоковано або Demo:Password не збігається з TT_WEB_PASSWORD. " +
                "Демо-користувачів створює .\\scripts\\db-rebuild.ps1.");
            return View(nameof(Login), form);
        }
        return await SignInAsync(user, returnUrl);
    }

    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Logout()
    {
        await HttpContext.SignOutAsync(CookieAuthenticationDefaults.AuthenticationScheme);
        return RedirectToAction(nameof(Login));
    }

    [HttpGet]
    public IActionResult Denied() => View();

    private LoginForm Prepare(LoginForm form)
    {
        form.DemoEnabled = demo.Value.Enabled;
        form.DemoOneClick = !string.IsNullOrEmpty(demo.Value.Password);
        return form;
    }

    private async Task<IActionResult> SignInAsync(AppUserRow user, string? returnUrl)
    {
        await Uow.CommitAsync();                       // зберігаємо last_login_at
        await HttpContext.SignInAsync(CookieAuthenticationDefaults.AuthenticationScheme, AppClaims.CreatePrincipal(user));
        return Url.IsLocalUrl(returnUrl) ? Redirect(returnUrl) : RedirectToLanding(AppRoles.Parse(user.Role));
    }

    private RedirectToActionResult RedirectToLanding(AppRole role)
    {
        var (action, controller) = Landing.For(role);
        return RedirectToAction(action, controller);
    }
}
