param(
    [int]$ParentPid,
    [string]$InstallDirectory,
    [string]$ManifestUrl,
    [string]$ManifestSignatureUrl
)

$ErrorActionPreference = 'Stop'
$logDir = Join-Path $env:LOCALAPPDATA 'YouTolmach\Updater'
[IO.Directory]::CreateDirectory($logDir) | Out-Null
$logFile = Join-Path $logDir 'update-launch.log'
$failed = $false

try {
    Start-Transcript -Path $logFile -Append | Out-Null

    while (Get-Process -Id $ParentPid -ErrorAction SilentlyContinue) {
        Start-Sleep -Milliseconds 500
    }

    & (Join-Path $PSScriptRoot 'UPDATE_ONLINE.ps1') `
        -InstallDirectory $InstallDirectory `
        -ManifestUrl $ManifestUrl `
        -ManifestSignatureUrl $ManifestSignatureUrl

    if (-not $?) {
        throw 'Online update failed.'
    }

    Write-Host 'YouTolmach update completed.'
}
catch {
    $failed = $true
    Write-Host ("UPDATE ERROR: " + $_.Exception.Message)
}
finally {
    try { Stop-Transcript | Out-Null } catch {}
}

if ($failed) { exit 1 }