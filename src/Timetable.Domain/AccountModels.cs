namespace Timetable.Domain;

/// <summary>Користувач після входу (fn_app_login) або поточний стан сесії (fn_app_session).</summary>
public sealed class AppUserRow
{
    public int Id { get; init; }
    public string Login { get; init; } = "";
    public string DisplayName { get; init; } = "";
    public string Role { get; init; } = AppRoles.Viewer;
    public int? TeacherId { get; init; }
    public int? GroupId { get; init; }
}

/// <summary>Рядок сторінки «Користувачі» (без хеша пароля — його не читає жодна роль).</summary>
public sealed class AccountRow
{
    public int Id { get; init; }
    public string Login { get; init; } = "";
    public string DisplayName { get; init; } = "";
    public string Role { get; init; } = AppRoles.Viewer;
    public int? TeacherId { get; init; }
    public string? Teacher { get; init; }
    public int? GroupId { get; init; }
    public string? GroupCode { get; init; }
    public bool IsActive { get; init; }
    public DateTime CreatedAt { get; init; }
    public DateTime? LastLoginAt { get; init; }

    public AppRole AppRole => AppRoles.Parse(Role);

    /// <summary>Прив'язка до особи: викладач або група студента.</summary>
    public string Binding => AppRole switch
    {
        Domain.AppRole.Teacher => Teacher ?? "—",
        Domain.AppRole.Student => GroupCode is null ? "—" : "група " + GroupCode,
        _ => ""
    };
}

/// <summary>Дані нового / зміненого облікового запису.</summary>
public sealed record AccountInput(string Login, string? DisplayName, AppRole Role, int? TeacherId, int? GroupId, string? Password);
