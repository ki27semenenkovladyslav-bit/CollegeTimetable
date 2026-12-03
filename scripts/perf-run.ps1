<#
.SYNOPSIS
    Run the query-optimization lab: EXPLAIN (ANALYZE, BUFFERS) for every variant
    of every query in perf/queries, results go to perf/results/<timestamp>/.
.PARAMETER Runs
    Warm-cache repetitions per variant (median is reported). Default 5.
.PARAMETER Only
    Run only query directories whose name starts with this prefix (e.g. q2);
    several prefixes are comma-separated (e.g. q7,q8,q9).
.EXAMPLE
    .\scripts\perf-run.ps1
    .\scripts\perf-run.ps1 -Only q4 -Runs 3
    .\scripts\perf-run.ps1 -Only 'q7,q8,q9'
#>
param(
    [int]$Runs = 5,
    [string]$Only = ''
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    docker compose exec -T -e RUNS=$Runs -e ONLY=$Only db bash /perf/run.sh
    if ($LASTEXITCODE -ne 0) { throw "perf run failed (exit code $LASTEXITCODE)" }
}
finally {
    Pop-Location
}
