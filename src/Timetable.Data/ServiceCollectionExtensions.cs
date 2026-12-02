using Microsoft.Extensions.DependencyInjection;
using Npgsql;

namespace Timetable.Data;

public static class ServiceCollectionExtensions
{
    /// <summary>Реєструє пул з'єднань (NpgsqlDataSource) і Unit of Work на час запиту.</summary>
    public static IServiceCollection AddTimetableData(this IServiceCollection services, string connectionString)
    {
        DapperSetup.Initialize();
        var builder = new NpgsqlDataSourceBuilder(connectionString);
        builder.ConnectionStringBuilder.ApplicationName ??= "CollegeTimetable.Web";
        services.AddSingleton(builder.Build());
        services.AddScoped<IUnitOfWork, UnitOfWork>();
        services.AddSingleton<AccountDirectory>();
        return services;
    }
}
