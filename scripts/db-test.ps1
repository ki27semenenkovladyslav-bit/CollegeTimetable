<#
.SYNOPSIS
    Run the business-rule tests in a throwaway database (timetable_test).
.PARAMETER Keep
    Keep the timetable_test database after the run (for debugging).
.EXAMPLE
    .\scripts\db-test.ps1
#>
param(
    [switch]$Keep
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    if ($Keep) {
        docker compose exec -T db bash /db/scripts/test.sh --keep
    }
    else {
        docker compose exec -T db bash /db/scripts/test.sh
    }
    if ($LASTEXITCODE -ne 0) { throw "Tests failed (exit code $LASTEXITCODE)" }
}
finally {
    Pop-Location
}
