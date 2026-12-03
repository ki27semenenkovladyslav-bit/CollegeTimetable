using System.Text.RegularExpressions;
using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Razor.TagHelpers;
using Microsoft.Extensions.Caching.Memory;
using Timetable.Data;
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
/// «Дзвінок» у бічному меню: розклад дзвінків і навчальний тиждень (номер, чисельник / знаменник).
/// Поточну пару й відлік до дзвінка рахує браузер за київським часом (ui.js). Розклад дзвінків
/// і тиждень кешуються, щоб не запитувати БД на кожній сторінці.
/// </summary>
public sealed class BellViewComponent(IUnitOfWork uow, IMemoryCache cache) : ViewComponent
{
    public async Task<IViewComponentResult> InvokeAsync()
    {
        var today = DateOnly.FromDateTime(DateTime.Today);
        var pairs = await cache.GetOrCreateAsync("ui:pairs", entry =>
        {
            entry.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(30);
            return uow.Calendar.GetPairsAsync();
        }) ?? [];
        var week = await cache.GetOrCreateAsync($"ui:week:{today:yyyyMMdd}", entry =>
        {
            entry.AbsoluteExpirationRelativeToNow = TimeSpan.FromMinutes(30);
            return uow.Calendar.GetWeekAsync(today);
        });
        return View(new BellModel(pairs, week, today));
    }
}
