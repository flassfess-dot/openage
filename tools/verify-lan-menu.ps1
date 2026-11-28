[CmdletBinding()]
param(
    [string]$Application = '',
    [string]$ClientApplication = '',
    [string]$OnlineDirectory = '',
    [string]$GuestOnlineDirectory = '',
    [string]$RelayRunRoot = '',
    [string]$Address = '127.0.0.1',
    [int]$Port = 39841,
    [int]$ClientPort = 0,
    [switch]$Headless,
    [switch]$MeasureLatency,
    [switch]$CheckOnlineCancel,
    [string]$OutputDirectory = ''
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repositoryRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$sourceRun = -not $Application
if ($ClientPort -eq 0) { $ClientPort = $Port }
if ($sourceRun) { $Application = Join-Path $repositoryRoot '.tools\godot-4.7.2\Godot_v4.7.2-stable_win64.exe' }
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $repositoryRoot ('.tmp\lan-menu-' + (Get-Date -Format 'yyyyMMdd-HHmmss')) }
New-Item -ItemType Directory -Path $OutputDirectory -Force | Out-Null
$OutputDirectory = (Resolve-Path -LiteralPath $OutputDirectory).Path
$processes = @()
$reports = @{}
try {
    foreach ($role in @('host', 'client')) {
        $reportPath = Join-Path $OutputDirectory ($role + '.json')
        $logPath = Join-Path $OutputDirectory ($role + '.log')
        foreach ($previous in @($reportPath, $logPath)) {
            if (Test-Path -LiteralPath $previous) { Remove-Item -LiteralPath $previous -Force }
        }
        $arguments = @('--log-file', ('"{0}"' -f $logPath))
        if ($Headless) { $arguments += '--headless' }
        if ($sourceRun) { $arguments += @('--path', ('"{0}"' -f (Join-Path $repositoryRoot 'prototype'))) }
        $rolePort = if ($role -eq 'host') { $Port } else { $ClientPort }
        $arguments += @('--', '--verify-lan-menu', ('--lan-role=' + $role), ('--lan-address=' + $Address), ('--lan-port=' + $rolePort), ('"--lan-output={0}"' -f $reportPath))
        if ($MeasureLatency) { $arguments += '--lan-latency-probe' }
        if ($CheckOnlineCancel -and $role -eq 'client') { $arguments += '--check-online-cancel' }
        $connectionDirectory = if ($role -eq 'client' -and $GuestOnlineDirectory) { $GuestOnlineDirectory } else { $OnlineDirectory }
        if ($connectionDirectory) { $arguments += ('"--online-directory={0}"' -f $connectionDirectory) }
        if ($RelayRunRoot) { $arguments += ('"--relay-run-root={0}"' -f $RelayRunRoot) }
        $roleApplication = if ($role -eq 'client' -and $ClientApplication) { $ClientApplication } else { $Application }
        $child = Start-Process -FilePath $roleApplication -ArgumentList $arguments -WindowStyle Hidden -PassThru
        $processes += $child
        Write-Output ('Started {0} PID {1}' -f $role, $child.Id)
        if ($role -eq 'host') {
            $deadline = [DateTime]::UtcNow.AddSeconds(45)
            $created = $false
            while ([DateTime]::UtcNow -lt $deadline -and -not $child.HasExited) {
                if (Test-Path -LiteralPath $reportPath) {
                    try { $state = Get-Content -LiteralPath $reportPath -Raw | ConvertFrom-Json; $created = 'room_created' -in $state.stages } catch { $created = $false }
                }
                if ($created) { break }
                Start-Sleep -Milliseconds 200
                $child.Refresh()
            }
            if (-not $created) { throw 'Host did not create its room through the menu.' }
        }
    }
    $deadline = [DateTime]::UtcNow.AddSeconds(240)
    while ([DateTime]::UtcNow -lt $deadline) {
        foreach ($child in $processes) { $child.Refresh() }
        if (@($processes | Where-Object { -not $_.HasExited }).Count -eq 0) { break }
        Start-Sleep -Milliseconds 500
    }
    for ($index = 0; $index -lt 2; $index++) {
        $role = @('host', 'client')[$index]
        $child = $processes[$index]
        if (-not $child.HasExited) { throw "$role timed out." }
        $child.WaitForExit()
        $logPath = Join-Path $OutputDirectory ($role + '.log')
        $engineErrors = @(Select-String -LiteralPath $logPath -Pattern 'SCRIPT ERROR:|ERROR:' | Where-Object { -not $_.Line.Contains('Failed to read the root certificate store') })
        if ($child.ExitCode -ne 0 -or $engineErrors.Count -gt 0) { throw "$role failed (exit $($child.ExitCode), engine errors $($engineErrors.Count))." }
        $reports[$role] = Get-Content -LiteralPath (Join-Path $OutputDirectory ($role + '.json')) -Raw | ConvertFrom-Json
        if (-not $reports[$role].passed) { throw "$role did not complete the menu-to-game flow." }
        if (-not $sourceRun -and -not $reports[$role].release) { throw "$role used an editor instead of a Release runtime." }
    }
    if ($reports.host.hash_240 -ne $reports.client.hash_240 -or -not $reports.host.hash_240) { throw 'Separate processes finished with different world hashes.' }
    Write-Output ('LAN menu flow passed in two processes (host port {0}, client {1}:{2}). Hash at tick 240: {3}' -f $Port, $Address, $ClientPort, $reports.host.hash_240)
    Write-Output ('Reports: ' + $OutputDirectory)
} catch {
    foreach ($role in @('host', 'client')) {
        $logPath = Join-Path $OutputDirectory ($role + '.log')
        if (Test-Path -LiteralPath $logPath) { Get-Content -LiteralPath $logPath -Tail 45 }
        $reportPath = Join-Path $OutputDirectory ($role + '.json')
        if (Test-Path -LiteralPath $reportPath) { Get-Content -LiteralPath $reportPath }
    }
    throw
} finally {
    foreach ($child in $processes) {
        if (-not $child.HasExited) { Stop-Process -Id $child.Id -Force }
        $child.Dispose()
    }
}
