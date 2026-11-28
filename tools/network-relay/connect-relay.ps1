[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][ValidateSet('Host', 'Guest')][string]$Role,
    [ValidateRange(1, 65535)][int]$LocalPort = 39741,
    [string]$ConnectionDirectory = $PSScriptRoot,
    [switch]$Once
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$ssh = (Get-Command ssh.exe -ErrorAction Stop).Source
$directory = (Resolve-Path -LiteralPath $ConnectionDirectory).Path
$config = Get-Content -LiteralPath (Join-Path $directory 'connection.json') -Raw | ConvertFrom-Json
$server = [Net.IPAddress]::Parse([string]$config.server).ToString()
$relayPort = [int]$config.relay_port
if ($relayPort -lt 1 -or $relayPort -gt 65535) { throw 'Invalid relay port.' }
$keyName = $Role.ToLowerInvariant() + '_id_ed25519'
$keyPath = Join-Path $directory $keyName
if (-not (Test-Path -LiteralPath $keyPath) -or -not (Test-Path -LiteralPath (Join-Path $directory 'known_hosts'))) {
    throw 'Extract the complete connection ZIP before starting it.'
}

# Windows OpenSSH requires the invitation key to be readable only by its owner.
# This applies to this generated game-only key, not to existing SSH credentials.
$identity = [Security.Principal.WindowsIdentity]::GetCurrent().User
$keyAcl = New-Object Security.AccessControl.FileSecurity
$keyAcl.SetAccessRuleProtection($true, $false)
$keyAcl.AddAccessRule((New-Object Security.AccessControl.FileSystemAccessRule($identity, 'FullControl', 'Allow')))
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    [IO.File]::SetAccessControl($keyPath, $keyAcl)
} else {
    [IO.FileSystemAclExtensions]::SetAccessControl([IO.FileInfo]::new($keyPath), $keyAcl)
}

$arguments = @('-N', '-T', '-p', [string]$relayPort, '-i', $keyName,
    '-o', 'UserKnownHostsFile=known_hosts', '-o', 'StrictHostKeyChecking=yes',
    '-o', 'IdentitiesOnly=yes', '-o', 'BatchMode=yes', '-o', 'ExitOnForwardFailure=yes',
    '-o', 'PermitLocalCommand=yes', '-o', 'LocalCommand=echo Connected to the game relay. You can start the game.',
    '-o', 'ConnectTimeout=8', '-o', 'ServerAliveInterval=3', '-o', 'ServerAliveCountMax=3')
if ($Role -eq 'Host') {
    $arguments += @('-R', ('127.0.0.1:39741:127.0.0.1:' + $LocalPort), ('rorhost@' + $server))
    Write-Host ('HOST: create a game room on port ' + $LocalPort + '.')
} else {
    $arguments += @('-L', ('127.0.0.1:' + $LocalPort + ':127.0.0.1:39741'), ('rorguest@' + $server))
    Write-Host ('GUEST: join 127.0.0.1 on port ' + $LocalPort + ' in the game menu.')
}
Write-Host 'Keep this window open during the match. Close it to disconnect.'
Write-Host 'A failed match does not resume automatically after reconnecting.'
Push-Location -LiteralPath $directory
try {
    do {
        Write-Host ('Connecting to the game relay at ' + $server + ':' + $relayPort + ' ...')
        & $ssh @arguments
        $connectionExitCode = $LASTEXITCODE
        if ($Once) { exit $connectionExitCode }
        Write-Host 'Connection ended. Retrying in 3 seconds; close this window to stop.'
        Start-Sleep -Seconds 3
    } while ($true)
} finally {
    Pop-Location
}
