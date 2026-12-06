[CmdletBinding()]
param(
    [string]$OnlineDirectory = ""
)

$ErrorActionPreference = "Stop"
. (Join-Path $PSScriptRoot "ror-build-common.ps1")

$repositoryRoot = Split-Path -Parent $PSScriptRoot
$releaseDirectory = Get-RoRReleaseDirectory -RepositoryRoot $repositoryRoot
$application = Join-Path $releaseDirectory "Rise of Rome Prototype.exe"
if (-not (Test-Path -LiteralPath $application -PathType Leaf)) {
    throw "Active Rise of Rome release is missing: $application"
}

$launch = @{
    FilePath = $application
    WorkingDirectory = $releaseDirectory
    WindowStyle = "Normal"
}
if ($OnlineDirectory) {
    $launch.ArgumentList = @("--", ('"--online-directory={0}"' -f $OnlineDirectory))
}
Start-Process @launch
