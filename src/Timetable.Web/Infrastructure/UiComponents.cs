using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Razor.TagHelpers;
using Microsoft.Extensions.Caching.Memory;
using Microsoft.Extensions.Primitives;
using Timetable.Data;
using Timetable.Domain;
using Timetable.Web.Models;

namespace Timetable.Web.Infrastructure;

/// <summary>
/// &lt;icon name="calendar" /&gt; → &lt;svg class="icon"&gt;&lt;use href="#i-calendar"/&gt;&lt;/svg&gt;.
/// Символи іконок — у Views/Shared/_Icons.cshtml (власний SVG-спрайт, без зовнішніх бібліотек).
/// </summary>
[HtmlTargetElement("icon", TagStructure = TagStructure.WithoutEndTag)]
public sealed partial class IconTagHelper : TagHelper
{
    public string Name { get; set; } = "";

    [HtmlAttributeName("class")]
    public string? CssClass { get; set; }

    public override void Process(TagHelperContext context, TagHelperOutput output)
    {
        if (!IconName().IsMatch(Name))
        {
            output.SuppressOutput();
            return;
        }
        output.TagName = "svg";
        output.TagMode = TagMode.StartTagAndEndTag;
        output.Attributes.SetAttribute("class", CssClass is null ? "icon" : "icon " + CssClass);
        output.Attributes.SetAttribute("aria-hidden", "true");
        output.Attributes.SetAttribute("focusable", "false");
        output.Content.SetHtmlContent($"<use href=\"#i-{Name}\"></use>");
    }

    [GeneratedRegex("^[a-z][a-z0-9-]*$")]
    private static partial Regex IconName();
}

/// <summary>
/// Спільний «маркер свіжості» кешу інтерфейсу: будь-який запит, що змінює дані (POST),
/// скидає всі закешовані лічильники й підсумки (див. Program.cs), тож після дії вони одразу актуальні.
/// </summary>
public sealed class UiCache
{
    private CancellationTokenSource _source = new();

    public IChangeToken Token => new CancellationChangeToken(_source.Token);

    public void Reset() => Interlocked.Exchange(ref _source, new CancellationTokenSource()).Cancel();
}

/// <summary>
/// Дані оболонки інтерфейсу з кешем: лічильники бічного меню, розклад дзвінків, підсумки навантаження.
/// Запити виконуються в транзакції запиту (роль користувача), кеш спільний — лише для навчальної частини
/// (однакові дані для диспетчера й адміністратора) і для публічного розкладу дзвінків.
/// </summary>
public sealed class UiData(IUnitOfWork uow, IMemoryCache cache, UiCache stamp)
{
    private Task<T?> Cached<T>(string key, TimeSpan ttl, Func<Task<T?>> load) =>
        cache.GetOrCreateAsync(key, entry =>
        {
            entry.AbsoluteExpirationRelativeToNow = ttl;
            entry.AddExpirationToken(stamp.Token);
            return load();
        });

    public static DateOnly Today => Kyiv.Today;

    public Task<int?> CurrentSemesterIdAsync() =>
        Cached($"ui:semester:{Today:yyyyMMdd}", TimeSpan.FromMinutes(30), () => uow.Calendar.GetCurrentSemesterIdAsync());

    /// <summary>Лічильники меню навчальної частини (~10 мс, кеш 60 с або до першої зміни даних).</summary>
    public async Task<NavCounters?> CountersAsync()
    {
        var semesterId = await CurrentSemesterIdAsync();
        return semesterId is null
            ? null
            : await Cached($"ui:counters:{Today:yyyyMMdd}", TimeSpan.FromSeconds(60),
                           () => uow.Dashboard.CountersAsync(semesterId.Value, Today));
    }

    public async Task<IReadOnlyList<PairSlotRow>> PairsAsync() =>
        await Cached<IReadOnlyList<PairSlotRow>>("ui:pairs", TimeSpan.FromMinutes(30), async () => await uow.Calendar.GetPairsAsync()) ?? [];

    public Task<StudyWeekInfo?> WeekAsync() =>
        Cached($"ui:week:{Today:yyyyMMdd}", TimeSpan.FromMinutes(30), () => uow.Calendar.GetWeekAsync(Today));

    /// <summary>Теплова карта зайнятості аудиторій (кеш 5 хв або до зміни даних).</summary>
    public async Task<IReadOnlyList<RoomHeatCell>> RoomHeatAsync(int semesterId) =>
        await Cached<IReadOnlyList<RoomHeatCell>>($"ui:roomheat:{semesterId}", TimeSpan.FromMinutes(5),
            async () => await uow.Dashboard.RoomHeatAsync(semesterId)) ?? [];

    /// <summary>Найбільше навантажені викладачі року (v_teacher_load, ~65 мс — кеш 5 хв або до зміни даних).</summary>
    public async Task<IReadOnlyList<TeacherLoadRow>> TopLoadAsync(int academicYearId, int count) =>
        await Cached<IReadOnlyList<TeacherLoadRow>>($"ui:topload:{academicYearId}", TimeSpan.FromMinutes(5),
            async () => (await uow.Workload.TeacherLoadsAsync(academicYearId, null)).Take(count).ToList()) ?? [];
}

/// <summary>
/// «Дзвінок» у бічному меню: розклад дзвінків і навчальний тиждень (номер, чисельник / знаменник).
/// Поточну пару й відлік до дзвінка рахує браузер за київським часом (ui.js).
/// </summary>
public sealed class BellViewComponent(UiData ui) : ViewComponent
{
    public async Task<IViewComponentResult> InvokeAsync() =>
        View(new BellModel(await ui.PairsAsync(), await ui.WeekAsync(), UiData.Today));
}
