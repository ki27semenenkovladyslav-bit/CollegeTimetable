using Dapper;
using Npgsql;
using Timetable.Domain;

namespace Timetable.Data;

/// <summary>
/// Поточний стан облікового запису для перевірки cookie на кожному запиті (fn_app_session).
/// Окреме коротке з'єднання поза Unit of Work: перевірка відбувається ще до того, як відома
/// роль користувача, тож вона не повинна відкривати транзакцію запиту з чужою роллю.
/// </summary>
public sealed class AccountDirectory(NpgsqlDataSource dataSource)
{
    public async Task<AppUserRow?> FindActiveAsync(string login, CancellationToken ct = default)
    {
        await using var connection = await dataSource.OpenConnectionAsync(ct);
        return await connection.QuerySingleOrDefaultAsync<AppUserRow>(new CommandDefinition(
            "SELECT id, login, display_name, role, teacher_id, group_id FROM timetable.fn_app_session(@login)",
            new { login }, cancellationToken: ct));
    }
}
