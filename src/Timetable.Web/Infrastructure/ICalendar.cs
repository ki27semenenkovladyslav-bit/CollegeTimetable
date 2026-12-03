using System.Globalization;
using System.Text;
using Timetable.Domain;

namespace Timetable.Web.Infrastructure;

/// <summary>
/// Тиждень занять у форматі iCalendar (RFC 5545) — для імпорту в Google Calendar, Outlook,
/// Apple Calendar. Час — у UTC (перераховано з Europe/Kyiv), скасовані заняття — STATUS:CANCELLED.
/// </summary>
public static class ICalendar
{
    private static readonly TimeZoneInfo Kyiv = FindKyiv();

    private static TimeZoneInfo FindKyiv()
    {
        foreach (var id in new[] { "Europe/Kyiv", "Europe/Kiev", "FLE Standard Time" })
        {
            try
            {
                return TimeZoneInfo.FindSystemTimeZoneById(id);
            }
            catch (Exception e) when (e is TimeZoneNotFoundException or InvalidTimeZoneException)
            {
                // наступний варіант ідентифікатора (IANA / Windows)
            }
        }
        return TimeZoneInfo.Local;
    }

    /// <param name="calendarName">Назва календаря (X-WR-CALNAME).</param>
    /// <param name="teacherPerspective">Календар викладача: в описі — група; студента — викладач.</param>
    /// <param name="meTeacherId">Викладач-власник календаря (щоб позначити його заміни).</param>
    public static byte[] Build(string calendarName, IEnumerable<LessonView> lessons, bool teacherPerspective, int? meTeacherId)
    {
        var sb = new StringBuilder();
        Line(sb, "BEGIN:VCALENDAR");
        Line(sb, "VERSION:2.0");
        Line(sb, "PRODID:-//CollegeTimetable//Rozklad zanyat//UK");
        Line(sb, "CALSCALE:GREGORIAN");
        Line(sb, "METHOD:PUBLISH");
        Line(sb, "X-WR-CALNAME:" + Escape(calendarName));
        Line(sb, "X-WR-TIMEZONE:Europe/Kyiv");
        var stamp = Utc(DateTime.UtcNow);

        foreach (var l in lessons)
        {
            var cancelled = l.Status == LessonStatuses.Cancelled;
            var description = new List<string>();
            if (teacherPerspective)
            {
                description.Add("Група: " + l.GroupLabel);
                if (l.SubstituteTeacherId is { } sub && sub == meTeacherId)
                {
                    description.Add("Заміна за викладача " + l.Teacher);
                }
                else if (l.Substitute is not null)
                {
                    description.Add("Передано на заміну: " + l.Substitute);
                }
            }
            else
            {
                description.Add("Викладач: " + (l.Substitute ?? l.Teacher));
                if (l.SubgroupNo is not null)
                {
                    description.Add("Підгрупа " + l.SubgroupNo);
                }
                if (l.Substitute is not null)
                {
                    description.Add("Заміна (за розкладом — " + l.Teacher + ")");
                }
            }
            if (cancelled)
            {
                description.Add("Заняття скасовано" + (l.CancelReason is null ? "" : ": " + l.CancelReason));
            }

            Line(sb, "BEGIN:VEVENT");
            Line(sb, $"UID:lesson-{l.Id}@collegetimetable");
            Line(sb, "DTSTAMP:" + stamp);
            Line(sb, "DTSTART:" + Utc(ToUtc(l.LessonDate, l.StartsAt)));
            Line(sb, "DTEND:" + Utc(ToUtc(l.LessonDate, l.EndsAt)));
            Line(sb, "SUMMARY:" + Escape((cancelled ? "[скасовано] " : "") + $"{l.Discipline} ({l.LessonType})"));
            Line(sb, "LOCATION:" + Escape("ауд. " + l.Classroom));
            Line(sb, "DESCRIPTION:" + Escape(string.Join("\n", description)));
            Line(sb, "STATUS:" + (cancelled ? "CANCELLED" : "CONFIRMED"));
            Line(sb, "END:VEVENT");
        }

        Line(sb, "END:VCALENDAR");
        return new UTF8Encoding(encoderShouldEmitUTF8Identifier: false).GetBytes(sb.ToString());
    }

    private static DateTime ToUtc(DateOnly date, TimeOnly time) =>
        TimeZoneInfo.ConvertTimeToUtc(DateTime.SpecifyKind(date.ToDateTime(time), DateTimeKind.Unspecified), Kyiv);

    private static string Utc(DateTime utc) => utc.ToString("yyyyMMdd'T'HHmmss'Z'", CultureInfo.InvariantCulture);

    /// <summary>Екранування тексту (RFC 5545, 3.3.11): \ ; , і переведення рядка.</summary>
    private static string Escape(string text) =>
        text.Replace("\\", "\\\\").Replace(";", "\\;").Replace(",", "\\,").Replace("\r\n", "\\n").Replace("\n", "\\n");

    /// <summary>Рядок вмісту з «згортанням» (RFC 5545, 3.1): не довше 75 октетів, продовження — з пробілу.</summary>
    private static void Line(StringBuilder sb, string content)
    {
        var octets = 0;
        var limit = 75;
        foreach (var rune in content.EnumerateRunes())
        {
            var size = rune.Utf8SequenceLength;
            if (octets + size > limit)
            {
                sb.Append("\r\n ");
                octets = 1;
                limit = 75;
            }
            sb.Append(rune.ToString());
            octets += size;
        }
        sb.Append("\r\n");
    }
}
