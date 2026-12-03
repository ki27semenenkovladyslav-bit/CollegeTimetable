using System.Globalization;
using System.Text.Encodings.Web;
using System.Text.Unicode;
using Microsoft.AspNetCore.Authentication.Cookies;
using Microsoft.Extensions.WebEncoders;
using Microsoft.AspNetCore.Authorization;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Infrastructure;

var builder = WebApplication.CreateBuilder(args);

// Пароль БД — лише в локальному файлі, якого немає в Git
builder.Configuration.AddJsonFile("appsettings.local.json", optional: true, reloadOnChange: false);

var culture = new CultureInfo("uk-UA");
CultureInfo.DefaultThreadCurrentCulture = culture;
CultureInfo.DefaultThreadCurrentUICulture = culture;

var connectionString = builder.Configuration.GetConnectionString("Timetable")
    ?? throw new InvalidOperationException(
        "Рядок підключення ConnectionStrings:Timetable не задано (див. src/Timetable.Web/appsettings.local.json).");

builder.Services.AddControllersWithViews();
builder.Services.Configure<RouteOptions>(o => o.LowercaseUrls = true);
// Кирилиця в HTML без перетворення на &#x…; (безпечне HTML-кодування спецсимволів лишається)
builder.Services.Configure<WebEncoderOptions>(o => o.TextEncoderSettings = new TextEncoderSettings(UnicodeRanges.All));
builder.Services.AddHttpContextAccessor();
// Кеш інтерфейсу: розклад дзвінків, тиждень, лічильники бічного меню, підсумки огляду (UiData)
builder.Services.AddMemoryCache();
builder.Services.AddSingleton<UiCache>();
builder.Services.AddScoped<UiData>();
builder.Services.AddScoped<IAppSession, HttpAppSession>();
// Автопідготовка запитів (кеш планів PostgreSQL) — розділ «Кеш планів» у docs/perf-report.md
builder.Services.AddTimetableData(connectionString, new DataOptions(
    builder.Configuration.GetValue<int?>("Database:MaxAutoPrepare"),
    builder.Configuration.GetValue<int?>("Database:AutoPrepareMinUsages")));
builder.Services.Configure<PerfOptions>(builder.Configuration.GetSection("Perf"));
builder.Services.Configure<DemoOptions>(builder.Configuration.GetSection("Demo"));

builder.Services
    .AddAuthentication(CookieAuthenticationDefaults.AuthenticationScheme)
    .AddCookie(o =>
    {
        o.LoginPath = "/account/login";
        o.LogoutPath = "/account/logout";
        o.AccessDeniedPath = "/account/denied";
        o.Cookie.Name = "tt.auth";
        o.Cookie.HttpOnly = true;
        o.Cookie.SameSite = SameSiteMode.Lax;
        o.ExpireTimeSpan = TimeSpan.FromHours(8);
        o.SlidingExpiration = true;
        // Роль, прив'язка й активність — з БД на кожному запиті (блокування діє одразу)
        o.Events.OnValidatePrincipal = AppClaims.ValidateAsync;
    });

builder.Services.AddAuthorizationBuilder()
    // Усі сторінки — лише для автентифікованих (крім [AllowAnonymous])
    .SetFallbackPolicy(new AuthorizationPolicyBuilder().RequireAuthenticatedUser().Build())
    .AddPolicy(Policies.EditSchedule, p => p.RequireRole(AppRoles.Dispatcher, AppRoles.Admin))
    .AddPolicy(Policies.Admin, p => p.RequireRole(AppRoles.Admin))
    .AddPolicy(Policies.ViewTimetable, p => p.RequireRole(AppRoles.Viewer, AppRoles.Dispatcher, AppRoles.Admin))
    .AddPolicy(Policies.Teacher, p => p.RequireRole(AppRoles.Teacher))
    .AddPolicy(Policies.Student, p => p.RequireRole(AppRoles.Student));

var app = builder.Build();

if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/home/error");
}

app.UseStaticFiles();
app.UseRouting();
app.UseAuthentication();
app.UseAuthorization();
// Будь-яка зміна даних (не GET) скидає кеш лічильників і підсумків інтерфейсу (UiData)
app.Use(async (context, next) =>
{
    await next();
    if (!HttpMethods.IsGet(context.Request.Method) && !HttpMethods.IsHead(context.Request.Method))
    {
        context.RequestServices.GetRequiredService<UiCache>().Reset();
    }
});

app.MapControllerRoute("default", "{controller=Home}/{action=Index}/{id?}");

app.Run();
