using Dapper;

namespace Timetable.Data.Repositories;

/// <summary>
/// Базовий репозиторій: відкритий SQL через Dapper у транзакції Unit of Work.
/// Читання — напряму; зміни — під SAVEPOINT (<see cref="UnitOfWork.GuardedAsync{T}"/>),
/// а помилки БД перетворюються на <see cref="DbRuleException"/>.
/// </summary>
public abstract class RepositoryBase
{
    private readonly UnitOfWork _uow;

    protected RepositoryBase(UnitOfWork uow) => _uow = uow;

    protected async Task<IReadOnlyList<T>> QueryAsync<T>(string sql, object? param = null, CancellationToken ct = default)
    {
        var (connection, transaction) = await _uow.GetContextAsync(ct);
        var rows = await connection.QueryAsync<T>(new CommandDefinition(sql, param, transaction, cancellationToken: ct));
        return rows.AsList();
    }

    protected async Task<T?> QuerySingleOrDefaultAsync<T>(string sql, object? param = null, CancellationToken ct = default)
    {
        var (connection, transaction) = await _uow.GetContextAsync(ct);
        return await connection.QuerySingleOrDefaultAsync<T>(new CommandDefinition(sql, param, transaction, cancellationToken: ct));
    }

    protected async Task<T> ScalarAsync<T>(string sql, object? param = null, CancellationToken ct = default)
    {
        var (connection, transaction) = await _uow.GetContextAsync(ct);
        return (await connection.ExecuteScalarAsync<T>(new CommandDefinition(sql, param, transaction, cancellationToken: ct)))!;
    }

    /// <summary>Команда, що змінює дані: виконується під SAVEPOINT.</summary>
    protected Task<int> ExecuteGuardedAsync(string sql, object? param = null, CancellationToken ct = default) =>
        _uow.GuardedAsync((connection, transaction) =>
            connection.ExecuteAsync(new CommandDefinition(sql, param, transaction, cancellationToken: ct)), ct);

    /// <summary>Команда зі скалярним результатом (напр. INSERT … RETURNING id) під SAVEPOINT.</summary>
    protected Task<T> ScalarGuardedAsync<T>(string sql, object? param = null, CancellationToken ct = default) =>
        _uow.GuardedAsync(async (connection, transaction) =>
            (await connection.ExecuteScalarAsync<T>(new CommandDefinition(sql, param, transaction, cancellationToken: ct)))!, ct);

    /// <summary>Кілька команд як одна атомарна зміна під SAVEPOINT.</summary>
    protected Task<T> GuardedAsync<T>(Func<Func<string, object?, Task<int>>, Task<T>> body, CancellationToken ct = default) =>
        _uow.GuardedAsync((connection, transaction) =>
            body((sql, param) => connection.ExecuteAsync(new CommandDefinition(sql, param, transaction, cancellationToken: ct))), ct);
}
