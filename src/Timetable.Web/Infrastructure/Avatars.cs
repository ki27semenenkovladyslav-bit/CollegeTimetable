using System.Globalization;
using System.Net;
using System.Text;

namespace Timetable.Web.Infrastructure;

/// <summary>
/// Згенерований аватар (SVG): ініціали на градієнті одного з приглушених тонів, сталого для кожної особи (від id).
/// Показується, доки особа не завантажила фото. Нічого не завантажується з інтернету.
/// </summary>
public static class Avatars
{
    public static byte[] Svg(string? fullName, int seed, bool student)
    {
        var initials = Initials(fullName);
        var (c1, c2) = Tones[(int)((uint)(seed * 2654435761u + (student ? 3u : 0u)) % (uint)Tones.Length)];
        var text = WebUtility.HtmlEncode(initials);
        var svg = new StringBuilder()
            .Append("<svg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 96 96'>")
            .Append("<defs><linearGradient id='g' x1='0' y1='0' x2='1' y2='1'>")
            .Append($"<stop offset='0' stop-color='{c1}'/><stop offset='1' stop-color='{c2}'/></linearGradient></defs>")
            .Append("<rect width='96' height='96' fill='url(#g)'/>")
            .Append("<circle cx='78' cy='16' r='26' fill='rgba(255,255,255,0.10)'/>")
            .Append(text.Length == 0
                ? "<circle cx='48' cy='38' r='15' fill='rgba(255,255,255,0.85)'/><path d='M18 86c4-18 17-26 30-26s26 8 30 26z' fill='rgba(255,255,255,0.85)'/>"
                : $"<text x='48' y='50' dy='0.35em' text-anchor='middle' font-family='Bahnschrift,Segoe UI,Arial,sans-serif' font-size='36' font-weight='600' fill='#fff'>{text}</text>")
            .Append("</svg>");
        return Encoding.UTF8.GetBytes(svg.ToString());
    }

    /// <summary>
    /// Приглушені тони (чорнило, бірюза, зелень, вохра, графіт, слива, цегла, сталь): добре стоять поруч
    /// і в світлій, і в темній темі, на відміну від довільного відтінку з повного кола.
    /// </summary>
    private static readonly (string From, string To)[] Tones =
    [
        ("#4d6bc6", "#2d4592"), ("#3f9a93", "#24675f"), ("#4f9a6a", "#2f6a48"), ("#c08a3e", "#8a5c22"),
        ("#6b7a90", "#465264"), ("#8a5f9e", "#5d3f6e"), ("#b8664a", "#82432f"), ("#4f86a8", "#2f5a75"),
    ];

    /// <summary>Ініціали «Прізвище Ім'я По батькові» → «ПІ» (прізвище й ім'я).</summary>
    public static string Initials(string? fullName)
    {
        if (string.IsNullOrWhiteSpace(fullName))
        {
            return "";
        }
        var parts = fullName.Split([' ', ','], StringSplitOptions.RemoveEmptyEntries);
        return string.Concat(parts.Take(2).Select(p => char.ToUpper(p[0], CultureInfo.CurrentCulture)));
    }
}
