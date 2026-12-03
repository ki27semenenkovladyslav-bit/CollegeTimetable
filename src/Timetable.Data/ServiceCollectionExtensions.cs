using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace Timetable.Data;

/// <summary>
/// Автоматична підготовка запитів Npgsql: запит, виконаний на з'єднанні щонайменше
/// <see cref="AutoPrepareMinUsages"/> разів, готується на сервері (PREPARE), і далі PostgreSQL
/// може використовувати кешований план замість повторного планування. 0 — вимкнено.
/// </summary>
public sealed record DataOptions(int? MaxAutoPrepare = null, int? AutoPrepareMinUsages = null);

public static class ServiceCollectionExtensions
{
    /// <summary>Реєструє пул з'єднань (NpgsqlDataSource) і Unit of Work на час запиту.</summary>
    public static IServiceCollection AddTimetableData(this IServiceCollection services, string connectionString,
                                                      DataOptions? options = null)
    {
        DapperSetup.Initialize();
        var builder = new NpgsqlDataSourceBuilder(connectionString);
        builder.ConnectionStringBuilder.ApplicationName ??= "CollegeTimetable.Web";
        if (options?.MaxAutoPrepare is { } maxAutoPrepare)
        {
            builder.ConnectionStringBuilder.MaxAutoPrepare = maxAutoPrepare;
        }
        if (options?.AutoPrepareMinUsages is { } minUsages)
        {
            builder.ConnectionStringBuilder.AutoPrepareMinUsages = minUsages;
        }
        services.AddSingleton(builder.Build());
        services.AddScoped<IUnitOfWork, UnitOfWork>();
        services.AddSingleton<AccountDirectory>();
        return services;
    }
}
