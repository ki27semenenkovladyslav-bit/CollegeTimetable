<#
.SYNOPSIS
    Rebuild the "timetable" database inside the Docker container:
    cluster roles -> fresh database -> schema -> generated data.
.PARAMETER Scale
    small - 2 academic years, ~40 groups, ~32k lessons (seconds)
    large - 13 academic years, ~900 groups, ~1.5M lessons (minutes; for EXPLAIN ANALYZE)
    none  - schema only
.EXAMPLE
    .\scripts\db-rebuild.ps1 -Scale large
#>
param(
    [ValidateSet('small', 'large', 'none')]
    [string]$Scale = 'small'
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    docker compose exec -T db bash /db/scripts/rebuild.sh $Scale
    if ($LASTEXITCODE -ne 0) { throw "rebuild.sh failed (exit code $LASTEXITCODE)" }
}
finally {
    Pop-Location
}
