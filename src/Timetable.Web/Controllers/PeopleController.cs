using Microsoft.AspNetCore.Authorization;
using Microsoft.AspNetCore.Mvc;
using Microsoft.Net.Http.Headers;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Infrastructure;
using Timetable.Web.Models;

namespace Timetable.Web.Controllers;

/// <summary>
/// Особи: профіль викладача, контингент групи, фото (або згенерований аватар), власні контакти й фото.
/// Що саме видно — вирішує БД (колонкові права й RLS); контролер лише просить дозволені ролі поля.
/// </summary>
public sealed class PeopleController(IUnitOfWork uow) : AppController(uow)
{
    private const int MaxPhotoBytes = 512 * 1024;

    // ---------------------------------------------------------------- профіль викладача
    [HttpGet("/people/teacher/{id:int}")]
    public async Task<IActionResult> Teacher(int id)
    {
        var role = User.AppRole();
        var profile = await Uow.People.TeacherAsync(id, role);
        if (profile is null)
        {
            return NotFound();
        }
        var semesterId = await Uow.Calendar.GetCurrentSemesterIdAsync() ?? 0;
        return View(new TeacherProfilePage
        {
            Profile = profile,
            Courses = await Uow.People.TeacherCoursesAsync(id, semesterId),
            CanEdit = role == AppRole.Admin,
            CanSeeTimetable = role is AppRole.Dispatcher or AppRole.Admin,
            SemesterId = semesterId
        });
    }

    // ---------------------------------------------------------------- контингент групи (навчальна частина)
    [Authorize(Policy = Policies.EditSchedule)]
    [HttpGet("/people/group/{id:int}")]
    public async Task<IActionResult> Group(int id)
    {
        var groups = await Uow.Groups.ListAsync(await Uow.Calendar.GetCurrentAcademicYearIdAsync() ?? 0);
        return View(new GroupStudentsPage
        {
            GroupId = id,
            GroupName = groups.FirstOrDefault(g => g.GroupId == id)?.GroupCode ?? $"#{id}",
            Students = await Uow.People.GroupStudentsAsync(id),
            CanEdit = User.AppRole() == AppRole.Admin
        });
    }

    // ---------------------------------------------------------------- фото й аватари
    [HttpGet("/photos/teacher/{id:int}")]
    public async Task<IActionResult> TeacherPhoto(int id)
    {
        var photo = await Uow.People.TeacherPhotoAsync(id);
        return photo is not null
            ? PhotoResult(photo)
            : AvatarResult(await Uow.People.TeacherNameAsync(id), id, student: false);
    }

    [HttpGet("/photos/student/{id:int}")]
    public async Task<IActionResult> StudentPhoto(int id)
    {
        var photo = await Uow.People.StudentPhotoAsync(id);
        return photo is not null
            ? PhotoResult(photo)
            : AvatarResult(await Uow.People.StudentNameAsync(id), id, student: true);
    }

    /// <summary>Фото поточного користувача: викладача чи студента, інакше — аватар з ініціалів імені.</summary>
    [HttpGet("/photos/me")]
    public async Task<IActionResult> MyPhoto()
    {
        var (teacherId, studentId) = await Uow.People.MeAsync();
        if (teacherId is { } t)
        {
            return await TeacherPhoto(t);
        }
        if (studentId is { } s)
        {
            return await StudentPhoto(s);
        }
        return AvatarResult(User.DisplayName(), User.AccountId() ?? 0, student: false);
    }

    // Кеш браузера: no-cache + ETag — щоразу коротка перевірка (зазвичай 304), тож нове фото видно одразу
    private IActionResult PhotoResult(PhotoRow photo) =>
        Cached(photo.Content, photo.ContentType, $"p{photo.UpdatedAt.Ticks:x}");

    private IActionResult AvatarResult(string? name, int seed, bool student)
    {
        var svg = Avatars.Svg(name, seed, student);
        return Cached(svg, "image/svg+xml", $"a{Convert.ToHexString(System.Security.Cryptography.SHA1.HashData(svg))[..16]}");
    }

    private IActionResult Cached(byte[] content, string type, string version)
    {
        var etag = new EntityTagHeaderValue($"\"{version}\"");
        Response.Headers.CacheControl = "private, no-cache";
        Response.Headers.ETag = etag.ToString();
        if (Request.Headers.IfNoneMatch.ToString().Contains(etag.Tag.ToString(), StringComparison.Ordinal))
        {
            return StatusCode(StatusCodes.Status304NotModified);
        }
        return File(content, type);
    }

    // ---------------------------------------------------------------- самообслуговування
    [HttpPost("/profile/photo")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UploadMyPhoto(IFormFile? photo, string? returnUrl)
    {
        if (await ReadPhotoAsync(photo) is { } p)
        {
            await SaveAsync(() => Uow.People.SetMyPhotoAsync(p.Content, p.Type), "Фото оновлено.");
        }
        return Back(returnUrl);
    }

    [HttpPost("/profile/photo/delete")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteMyPhoto(string? returnUrl)
    {
        await SaveAsync(() => Uow.People.DeleteMyPhotoAsync(), "Фото видалено — показується аватар з ініціалів.");
        return Back(returnUrl);
    }

    [HttpPost("/profile/contacts")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> SaveMyContacts(string? email, string? phone, string? returnUrl)
    {
        await SaveAsync(() => Uow.People.SetMyContactsAsync(email, PhoneFormat.Normalize(phone)), "Контакти збережено.");
        return Back(returnUrl);
    }

    // ---------------------------------------------------------------- адміністратор: фото будь-кого
    [Authorize(Policy = Policies.Admin)]
    [HttpPost("/people/teacher/{id:int}/photo")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UploadTeacherPhoto(int id, IFormFile? photo, string? returnUrl)
    {
        if (await ReadPhotoAsync(photo) is { } p)
        {
            await SaveAsync(() => Uow.People.SetTeacherPhotoAsync(id, p.Content, p.Type), "Фото викладача оновлено.");
        }
        return Back(returnUrl);
    }

    [Authorize(Policy = Policies.Admin)]
    [HttpPost("/people/teacher/{id:int}/photo/delete")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteTeacherPhoto(int id, string? returnUrl)
    {
        await SaveAsync(() => Uow.People.DeleteTeacherPhotoAsync(id), "Фото викладача видалено.");
        return Back(returnUrl);
    }

    [Authorize(Policy = Policies.Admin)]
    [HttpPost("/people/student/{id:int}/photo")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> UploadStudentPhoto(int id, IFormFile? photo, string? returnUrl)
    {
        if (await ReadPhotoAsync(photo) is { } p)
        {
            await SaveAsync(() => Uow.People.SetStudentPhotoAsync(id, p.Content, p.Type), "Фото студента оновлено.");
        }
        return Back(returnUrl);
    }

    [Authorize(Policy = Policies.Admin)]
    [HttpPost("/people/student/{id:int}/photo/delete")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteStudentPhoto(int id, string? returnUrl)
    {
        await SaveAsync(() => Uow.People.DeleteStudentPhotoAsync(id), "Фото студента видалено.");
        return Back(returnUrl);
    }

    // ---------------------------------------------------------------- допоміжне
    /// <summary>Попередня перевірка файлу (розмір і тип); остаточну — сигнатуру вмісту — робить БД (CHECK).</summary>
    private async Task<(byte[] Content, string Type)?> ReadPhotoAsync(IFormFile? photo)
    {
        if (photo is null || photo.Length == 0)
        {
            TempData.Error("Оберіть файл зображення.");
            return null;
        }
        if (photo.Length > MaxPhotoBytes)
        {
            TempData.Error("Фото має бути до 512 КБ (у браузері з увімкненим JavaScript воно стискається автоматично).",
                           "ck_photo_size");
            return null;
        }
        var type = photo.ContentType switch
        {
            "image/jpeg" or "image/png" or "image/webp" => photo.ContentType,
            _ => null
        };
        if (type is null)
        {
            TempData.Error("Фото — лише JPEG, PNG або WebP.");
            return null;
        }
        using var buffer = new MemoryStream();
        await photo.CopyToAsync(buffer);
        return (buffer.ToArray(), type);
    }

    private async Task SaveAsync(Func<Task<int>> action, string success)
    {
        try
        {
            await action();
            await Uow.CommitAsync();
            TempData.Success(success);
        }
        catch (DbRuleException e)
        {
            TempData.Error(e.Message, e.TechnicalCode);
        }
    }

    private IActionResult Back(string? returnUrl) =>
        !string.IsNullOrEmpty(returnUrl) && Url.IsLocalUrl(returnUrl) ? LocalRedirect(returnUrl) : RedirectToAction("Index", "Home");
}
