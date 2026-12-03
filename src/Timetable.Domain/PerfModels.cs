namespace Timetable.Domain;

/// <summary>Прогін лабораторії оптимізації (perf.run).</summary>
public sealed class PerfRun
{
    public long Id { get; init; }
    public DateTime StartedAt { get; init; }
    public string Label { get; init; } = "";
    public int Runs { get; init; }
    public string Settings { get; init; } = "{}";
    public string DataVolume { get; init; } = "{}";
}

/// <summary>Зведення варіанта запиту (perf.v_summary + створені об'єкти).</summary>
public sealed class PerfVariant
{
    public string QueryCode { get; init; } = "";
    public string Variant { get; init; } = "";
    public decimal? MedianMs { get; init; }
    public decimal? MinMs { get; init; }
    public decimal? MaxMs { get; init; }
    public decimal? ColdMs { get; init; }
    public decimal? PlanningMs { get; init; }
    public long? SharedHit { get; init; }
    public long? ColdSharedRead { get; init; }
    public long? TempWritten { get; init; }
    public decimal? ActualRows { get; init; }
    public string? TopNode { get; init; }
    public string? Objects { get; init; }
}

/// <summary>Підсумок знімка pg_stat_statements запитів застосунку (perf.statement_snapshot).</summary>
public sealed class PlanCacheSnapshot
{
    public string Label { get; init; } = "";
    public DateTime TakenAt { get; init; }
    public long Calls { get; init; }
    public long Plans { get; init; }
    public decimal PlanMs { get; init; }
    public decimal ExecMs { get; init; }
}
