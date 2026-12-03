using Dapper;
using Npgsql;
using Timetable.Data.Repositories;
using Timetable.Domain;

namespace Timetable.Data;

/// <summary>Хто виконує запит: логін (для аудиту) і роль (для SET LOCAL ROLE).</summary>
public interface IAppSession
{
    string? Login { get; }
    AppRole Role { get; }
}

/// <summary>
/// Одиниця роботи: одна транзакція PostgreSQL на HTTP-запит, спільна для всіх репозиторіїв.
/// </summary>
public interface IUnitOfWork : IAsyncDisposable
{
    CalendarRepository Calendar { get; }
    LookupRepository Lookups { get; }
    TeacherRepository Teachers { get; }
    ClassroomRepository Classrooms { get; }
    DisciplineRepository Disciplines { get; }
    GroupRepository Groups { get; }
    WorkloadRepository Workload { get; }
    ScheduleRepository Schedule { get; }
    PerfRepository Perf { get; }
    UserRepository Users { get; }
    DashboardRepository Dashboard { get; }
    JournalRepository Journal { get; }
    CabinetRepository Cabinet { get; }
    StudentRepository Student { get; }
    HistoryRepository History { get; }
    PeopleRepository People { get; }

    /// <summary>Попередження (RAISE WARNING) з тригерів, напр. «перевищення норми ставки».</summary>
    IReadOnlyList<string> Notices { get; }

    /// <summary>Фіксує транзакцію. Відкладені обмеження перевіряються саме тут.</summary>
    Task CommitAsync(CancellationToken ct = default);
}

public sealed class UnitOfWork : IUnitOfWork
{
    private readonly NpgsqlDataSource _dataSource;
    private readonly IAppSession _session;
    private readonly List<string> _notices = [];
    private NpgsqlConnection? _connection;
    private NpgsqlTransaction? _transaction;
    private int _savepointCounter;

    public UnitOfWork(NpgsqlDataSource dataSource, IAppSession session)
    {
        _dataSource = dataSource;
        _session = session;
        Calendar = new CalendarRepository(this);
        Lookups = new LookupRepository(this);
        Teachers = new TeacherRepository(this);
        Classrooms = new ClassroomRepository(this);
        Disciplines = new DisciplineRepository(this);
        Groups = new GroupRepository(this);
        Workload = new WorkloadRepository(this);
        Schedule = new ScheduleRepository(this);
        Perf = new PerfRepository(this);
        Users = new UserRepository(this);
        Dashboard = new DashboardRepository(this);
        Journal = new JournalRepository(this);
        Cabinet = new CabinetRepository(this);
        Student = new StudentRepository(this);
        History = new HistoryRepository(this);
        People = new PeopleRepository(this);
    }

    public CalendarRepository Calendar { get; }
    public LookupRepository Lookups { get; }
    public TeacherRepository Teachers { get; }
    public ClassroomRepository Classrooms { get; }
    public DisciplineRepository Disciplines { get; }
    public GroupRepository Groups { get; }
    public WorkloadRepository Workload { get; }
    public ScheduleRepository Schedule { get; }
    public PerfRepository Perf { get; }
    public UserRepository Users { get; }
    public DashboardRepository Dashboard { get; }
    public JournalRepository Journal { get; }
    public CabinetRepository Cabinet { get; }
    public StudentRepository Student { get; }
    public HistoryRepository History { get; }
    public PeopleRepository People { get; }

    public IReadOnlyList<string> Notices => _notices;

    /// <summary>
    /// Відкриває з'єднання й транзакцію при першому зверненні: роль БД = роль користувача,
    /// логін — у налаштування timetable.app_user (його читає журнал змін change_log).
    /// </summary>
    internal async Task<(NpgsqlConnection Connection, NpgsqlTransaction Transaction)> GetContextAsync(CancellationToken ct)
    {
        if (_connection is null || _transaction is null)
        {
            var connection = await _dataSource.OpenConnectionAsync(ct);
            connection.Notice += (_, e) =>
            {
                if (e.Notice.InvariantSeverity is "WARNING" or "NOTICE")
                {
                    _notices.Add(e.Notice.MessageText);
                }
            };
            var transaction = await connection.BeginTransactionAsync(ct);
            // Ім'я ролі береться лише з переліку AppRole — підстановка безпечна
            await connection.ExecuteAsync(new CommandDefinition(
                $"SET LOCAL ROLE {_session.Role.ToDbRole()}", transaction: transaction, cancellationToken: ct));
            if (_session.Login is not null)
            {
                await connection.ExecuteAsync(new CommandDefinition(
                    "SELECT set_config('timetable.app_user', @login, true)",
                    new { login = _session.Login }, transaction, cancellationToken: ct));
            }
            _connection = connection;
            _transaction = transaction;
        }
        return (_connection, _transaction);
    }

    /// <summary>
    /// Виконує дію під SAVEPOINT: якщо БД відхилить зміну, відкочується лише вона,
    /// а транзакція лишається придатною (напр. щоб одразу запитати деталі конфлікту).
    /// </summary>
    internal async Task<T> GuardedAsync<T>(Func<NpgsqlConnection, NpgsqlTransaction, Task<T>> action, CancellationToken ct)
    {
        var (connection, transaction) = await GetContextAsync(ct);
        var savepoint = $"sp_{++_savepointCounter}";
        await transaction.SaveAsync(savepoint, ct);
        try
        {
            var result = await action(connection, transaction);
            await transaction.ReleaseAsync(savepoint, ct);
            return result;
        }
        catch (PostgresException e)
        {
            await transaction.RollbackAsync(savepoint, ct);
            throw DbErrorTranslator.Translate(e);
        }
    }

    public async Task CommitAsync(CancellationToken ct = default)
    {
        if (_transaction is null)
        {
            return;
        }
        try
        {
            await _transaction.CommitAsync(ct);
        }
        catch (PostgresException e)
        {
            throw DbErrorTranslator.Translate(e);
        }
        finally
        {
            await CloseAsync();
        }
    }

    public async ValueTask DisposeAsync()
    {
        if (_transaction is not null)
        {
            try
            {
                await _transaction.RollbackAsync();
            }
            catch (InvalidOperationException)
            {
                // транзакція вже завершена
            }
        }
        await CloseAsync();
    }

    private async Task CloseAsync()
    {
        if (_transaction is not null)
        {
            await _transaction.DisposeAsync();
            _transaction = null;
        }
        if (_connection is not null)
        {
            await _connection.DisposeAsync();
            _connection = null;
        }
    }
}
