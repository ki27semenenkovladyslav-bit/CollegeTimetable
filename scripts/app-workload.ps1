<#
.SYNOPSIS
    Scripted workload of the web app: logs in as each of the five demo roles (Development quick
    login, Demo:Password must be set) and requests their pages several times. Used together with
    perf/app_snapshot.sh to compare pg_stat_statements with and without Npgsql auto-prepare.
.PARAMETER BaseUrl
    Address of the running web app. Default http://localhost:5084.
.PARAMETER Iterations
    How many times every page is requested. Default 10.
.EXAMPLE
    .\scripts\app-workload.ps1 -Iterations 20
#>
param(
    [string]$BaseUrl = 'http://localhost:5084',
    [int]$Iterations = 10
)
$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

function Get-Token([string]$html) {
    if ($html -match '__RequestVerificationToken"[^>]*value="([^"]+)"') { return $Matches[1] }
    throw 'Anti-forgery token not found on the login page'
}

function New-RoleSession([string]$login) {
    $session = $null
    $page = Invoke-WebRequest "$BaseUrl/account/login" -UseBasicParsing -SessionVariable session
    $body = @{ login = $login; __RequestVerificationToken = (Get-Token $page.Content) }
    $null = Invoke-WebRequest "$BaseUrl/account/demo" -Method Post -Body $body -WebSession $session -UseBasicParsing
    return $session
}

$today = Get-Date
$monday = $today.AddDays(-(([int]$today.DayOfWeek + 6) % 7)).Date
$week = { param($offset) $monday.AddDays(7 * $offset).ToString('yyyy-MM-dd') }

$scenarios = [ordered]@{
    'teacher'    = @('/cabinet', "/cabinet?week=$(& $week -1)", "/cabinet?week=$(& $week 1)")
    'student'    = @('/student', "/student?week=$(& $week -1)")
    'dispatcher' = @('/', '/timetable', '/timetable?mode=Teacher', '/journal', '/journal?mode=Teacher',
                     '/workload', '/workload/teachers')
    'viewer'     = @('/timetable', '/timetable?mode=Classroom')
    'admin'      = @('/users', '/history')
}

$results = @()
foreach ($role in $scenarios.Keys) {
    $session = New-RoleSession $role
    foreach ($path in $scenarios[$role]) {
        $times = for ($i = 0; $i -lt $Iterations; $i++) {
            (Measure-Command {
                $r = Invoke-WebRequest "$BaseUrl$path" -WebSession $session -UseBasicParsing
                if ($r.StatusCode -ne 200 -or $r.BaseResponse.ResponseUri.AbsolutePath -like '/account/*') {
                    throw "Unexpected response for $role $path"
                }
            }).TotalMilliseconds
        }
        $sorted = $times | Sort-Object
        $results += [pscustomobject]@{
            Role     = $role
            Page     = $path
            MedianMs = [math]::Round($sorted[[int][math]::Floor($sorted.Count / 2)], 1)
            MinMs    = [math]::Round($sorted[0], 1)
        }
    }
}

$results | Format-Table -AutoSize
"Requests: $($results.Count * $Iterations)"
