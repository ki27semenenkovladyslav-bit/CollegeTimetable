namespace Timetable.Domain;

/// <summary>
/// Роль користувача застосунку. Кожній ролі відповідає групова роль PostgreSQL,
/// яку застосунок вмикає на час транзакції (<c>SET LOCAL ROLE</c>), тож права
/// перевіряє ще й сама БД.
/// </summary>
public enum AppRole
{
    Viewer,
    Student,
    Teacher,
    Dispatcher,
    Admin
}

public static class AppRoles
{
    public const string Viewer = "viewer";
    public const string Student = "student";
    public const string Teacher = "teacher";
    public const string Dispatcher = "dispatcher";
    public const string Admin = "admin";

    /// <summary>Усі ролі — від найширших прав до найвужчих (для списків вибору).</summary>
    public static readonly IReadOnlyList<AppRole> All =
        [AppRole.Admin, AppRole.Dispatcher, AppRole.Teacher, AppRole.Student, AppRole.Viewer];

    public static AppRole Parse(string? value) => value switch
    {
        Admin => AppRole.Admin,
        Dispatcher => AppRole.Dispatcher,
        Teacher => AppRole.Teacher,
        Student => AppRole.Student,
        _ => AppRole.Viewer
    };

    /// <summary>Значення enum app_role у БД.</summary>
    public static string ToCode(this AppRole role) => role switch
    {
        AppRole.Admin => Admin,
        AppRole.Dispatcher => Dispatcher,
        AppRole.Teacher => Teacher,
        AppRole.Student => Student,
        _ => Viewer
    };

    /// <summary>Групова роль БД, від імені якої виконується транзакція.</summary>
    public static string ToDbRole(this AppRole role) => "tt_" + role.ToCode();

    public static string ToDisplayName(this AppRole role) => role switch
    {
        AppRole.Admin => "адміністратор",
        AppRole.Dispatcher => "диспетчер",
        AppRole.Teacher => "викладач",
        AppRole.Student => "студент",
        _ => "переглядач"
    };

    /// <summary>Працівник навчальної частини: навантаження, розклад, журнал.</summary>
    public static bool IsStaff(this AppRole role) => role is AppRole.Dispatcher or AppRole.Admin;
}
