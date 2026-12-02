namespace Timetable.Domain;

/// <summary>
/// Роль користувача застосунку. Кожній ролі відповідає групова роль PostgreSQL,
/// яку застосунок вмикає на час транзакції (<c>SET LOCAL ROLE</c>), тож права
/// перевіряє ще й сама БД.
/// </summary>
public enum AppRole
{
    Viewer,
    Dispatcher,
    Admin
}

public static class AppRoles
{
    public const string Viewer = "viewer";
    public const string Dispatcher = "dispatcher";
    public const string Admin = "admin";

    public static AppRole Parse(string? value) => value switch
    {
        Admin => AppRole.Admin,
        Dispatcher => AppRole.Dispatcher,
        _ => AppRole.Viewer
    };

    /// <summary>Групова роль БД, від імені якої виконується транзакція.</summary>
    public static string ToDbRole(this AppRole role) => role switch
    {
        AppRole.Admin => "tt_admin",
        AppRole.Dispatcher => "tt_dispatcher",
        _ => "tt_viewer"
    };

    public static string ToDisplayName(this AppRole role) => role switch
    {
        AppRole.Admin => "адміністратор",
        AppRole.Dispatcher => "диспетчер",
        _ => "перегляд"
    };
}
