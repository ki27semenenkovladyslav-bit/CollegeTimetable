<#
.SYNOPSIS
    Open an interactive psql session in the container (no local psql needed).
.PARAMETER Database
    Database name (default: timetable).
.PARAMETER User
    Role to connect as (default: postgres; try tt_readonly or tt_app).
.EXAMPLE
    .\scripts\db-psql.ps1
    .\scripts\db-psql.ps1 -User tt_readonly
#>
param(
    [string]$Database = 'timetable',
    [string]$User = 'postgres'
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
Push-Location (Split-Path -Parent $PSScriptRoot)
try {
    docker compose exec db psql -U $User -d $Database
}
finally {
    Pop-Location
}
