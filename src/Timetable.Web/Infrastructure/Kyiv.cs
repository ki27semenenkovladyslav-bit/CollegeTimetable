namespace Timetable.Web.Infrastructure;

/// <summary>
/// Київський час для всього застосунку. Коледж працює за київським часом, і БД налаштовано так само
/// (timezone = Europe/Kyiv), тож «сьогодні», поточний тиждень і час змін не залежать від того,
/// у якому часовому поясі налаштовано комп'ютер чи контейнер сервера.
/// </summary>
public static class Kyiv
{
    public static readonly TimeZoneInfo Zone = Find();

    private static TimeZoneInfo Find()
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

    public static DateTime Now => TimeZoneInfo.ConvertTimeFromUtc(DateTime.UtcNow, Zone);

    public static DateOnly Today => DateOnly.FromDateTime(Now);

    /// <summary>Мітка часу з БД (timestamptz → UTC) у київському часі.</summary>
    public static DateTime ToKyiv(this DateTime value) => value.Kind switch
    {
        DateTimeKind.Utc => TimeZoneInfo.ConvertTimeFromUtc(value, Zone),
        DateTimeKind.Local => TimeZoneInfo.ConvertTime(value, Zone),
        _ => value
    };

    public static DateTime? ToKyiv(this DateTime? value) => value?.ToKyiv();
}
