[CmdletBinding()]
param([string]$OutputDirectory = '')
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$repositoryRoot = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..\..')).Path
$version = '10.4.0.0p1-Preview'
$sourceUrl = 'https://github.com/PowerShell/Win32-OpenSSH/releases/download/' + $version + '/OpenSSH-Win64.zip'
$expectedArchiveHash = 'b67ff8becd203502190ec42ac7787c24c2cd3325ed7700485fe7a1c83d2a7957'
$cache = Join-Path $repositoryRoot '.tools\openssh-10.4.0.0'
if (-not $OutputDirectory) { $OutputDirectory = Join-Path $cache 'client' }
$OutputDirectory = [IO.Path]::GetFullPath($OutputDirectory)
if (-not $OutputDirectory.StartsWith($repositoryRoot + '\', [StringComparison]::OrdinalIgnoreCase)) { throw 'The portable runtime must stay inside the workspace.' }
New-Item -ItemType Directory -Path $cache,$OutputDirectory -Force | Out-Null
$archive = Join-Path $cache 'OpenSSH-Win64.zip'
if (-not (Test-Path -LiteralPath $archive)) {
    $download = Join-Path $cache ('download-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    Invoke-WebRequest -Uri $sourceUrl -OutFile $download
    if ((Get-FileHash -LiteralPath $download -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedArchiveHash) { throw 'Downloaded OpenSSH checksum mismatch.' }
    Move-Item -LiteralPath $download -Destination $archive
}
if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant() -ne $expectedArchiveHash) { throw 'Cached OpenSSH checksum mismatch.' }
Add-Type -AssemblyName System.IO.Compression.FileSystem
$packed = [IO.Compression.ZipFile]::OpenRead($archive)
$files = [ordered]@{}
try {
    # Fixed allowlist: no SSH server, installer, agent, shell host or file-transfer tools.
    foreach ($name in @('ssh.exe', 'libcrypto.dll', 'LICENSE.txt', 'NOTICE.txt')) {
        $entry = $packed.GetEntry('OpenSSH-Win64/' + $name)
        if ($null -eq $entry) { throw ('Missing portable dependency: ' + $name) }
        $destination = Join-Path $OutputDirectory $name
        if (-not (Test-Path -LiteralPath $destination)) { [IO.Compression.ZipFileExtensions]::ExtractToFile($entry, $destination, $false) }
        $stream = $entry.Open()
        $hasher = [Security.Cryptography.SHA256]::Create()
        try { $expected = ([BitConverter]::ToString($hasher.ComputeHash($stream))).Replace('-', '').ToLowerInvariant() } finally { $hasher.Dispose(); $stream.Dispose() }
        $actual = (Get-FileHash -LiteralPath $destination -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($actual -ne $expected) { throw ('Existing portable file differs from official archive: ' + $name) }
        $files[$name] = $actual
    }
} finally { $packed.Dispose() }
$signatures = [ordered]@{}
foreach ($name in @('ssh.exe', 'libcrypto.dll')) {
    $signature = Get-AuthenticodeSignature -LiteralPath (Join-Path $OutputDirectory $name)
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notlike '*O=Microsoft Corporation*') { throw ('Microsoft signature validation failed: ' + $name + ' (' + $signature.Status + ')') }
    $signatures[$name] = @{ status = [string]$signature.Status; subject = $signature.SignerCertificate.Subject; thumbprint = $signature.SignerCertificate.Thumbprint }
}
$manifest = [ordered]@{ version = $version; upstream = 'https://github.com/PowerShell/Win32-OpenSSH/releases/tag/' + $version; source_url = $sourceUrl; archive_sha256 = $expectedArchiveHash; files = $files; signatures = $signatures; installation_required = $false }
$manifest | ConvertTo-Json -Depth 6 | Set-Content -LiteralPath (Join-Path $OutputDirectory 'runtime-manifest.json') -Encoding UTF8
Write-Output ('Portable OpenSSH prepared: ' + $OutputDirectory)
$signatures | ConvertTo-Json -Depth 4
