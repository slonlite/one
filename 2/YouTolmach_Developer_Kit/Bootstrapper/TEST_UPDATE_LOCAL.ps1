[CmdletBinding()]
param()
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$bootstrapper = $PSScriptRoot
$generator = Join-Path $bootstrapper "GENERATE_UPDATE_MANIFEST.ps1"
$updater = Join-Path $bootstrapper "UPDATE_PORTABLE.ps1"
foreach ($required in @($generator,$updater)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Required script missing: $required" }
}
$testRoot = Join-Path ([IO.Path]::GetTempPath()) ("YouTolmach-Update-Test-" + [Guid]::NewGuid().ToString("N"))
$install = Join-Path $testRoot "Installed"
$packages = Join-Path $testRoot "Packages"
[IO.Directory]::CreateDirectory($install) | Out-Null
[IO.Directory]::CreateDirectory($packages) | Out-Null
try {
    [IO.File]::WriteAllText((Join-Path $install "YouTolmach.exe"),"old-app")
    [IO.Directory]::CreateDirectory((Join-Path $install "Tools")) | Out-Null
    [IO.File]::WriteAllText((Join-Path $install "Tools\old-tool.txt"),"old-tool")
    [IO.Directory]::CreateDirectory((Join-Path $install "Output")) | Out-Null
    [IO.File]::WriteAllText((Join-Path $install "Output\keep.txt"),"user-output")
    [IO.Directory]::CreateDirectory((Join-Path $install "Logs")) | Out-Null
    [IO.File]::WriteAllText((Join-Path $install "Logs\keep.log"),"user-log")
    [IO.Directory]::CreateDirectory((Join-Path $install "Settings")) | Out-Null
    [IO.File]::WriteAllText((Join-Path $install "Settings\keep.json"),"user-settings")

    # Имитируем аварийное завершение после замены одного файла, но до отметки транзакции completed.
    $interruptedRoot = Join-Path $install ".YouTolmach_Update\interrupted-test"
    $interruptedBackup = Join-Path $interruptedRoot "backup\Tools\old-tool.txt"
    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($interruptedBackup)) | Out-Null
    $oldToolPath = Join-Path $install "Tools\old-tool.txt"
    $oldToolHash = (Get-FileHash -LiteralPath $oldToolPath -Algorithm SHA256).Hash.ToLowerInvariant()
    Copy-Item -LiteralPath $oldToolPath -Destination $interruptedBackup
    [IO.File]::WriteAllText($oldToolPath,"interrupted-new-tool")
    $interruptedNewHash = (Get-FileHash -LiteralPath $oldToolPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $interruptedJournal = [pscustomobject]@{
        product="YouTolmach"
        releaseVersion="0.5.0-interrupted-test"
        startedUtc=[DateTime]::UtcNow.ToString('o')
        status="applying"
        files=@([pscustomobject]@{
            path="Tools/old-tool.txt"
            existed=$true
            originalSha256=$oldToolHash
            newSha256=$interruptedNewHash
            status="applied"
        })
    }
    [IO.File]::WriteAllText((Join-Path $interruptedRoot "transaction.json"),($interruptedJournal | ConvertTo-Json -Depth 8))

    $newApp = Join-Path $testRoot "YouTolmach.exe"
    $newTool = Join-Path $testRoot "new-tool.txt"
    [IO.File]::WriteAllText($newApp,"new-app-v0.5.1")
    [IO.File]::WriteAllText($newTool,"new-tool-v2")
    $zipPath = Join-Path $packages "app-core.zip"
    $archive = [IO.Compression.ZipFile]::Open($zipPath,[IO.Compression.ZipArchiveMode]::Create)
    try {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$newApp,"YouTolmach.exe",[IO.Compression.CompressionLevel]::Optimal) | Out-Null
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($archive,$newTool,"Tools/new-tool.txt",[IO.Compression.CompressionLevel]::Optimal) | Out-Null
    } finally { $archive.Dispose() }

    $manifestPath = Join-Path $testRoot "manifest.update.json"
    & $generator -PackageDirectory $packages -ReleaseVersion "0.5.1-test" -OutputPath $manifestPath
    $manifestHash = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash

    & $updater -InstallDirectory $install -ManifestPath $manifestPath -ManifestSha256 $manifestHash -PackageDirectory $packages -Confirm:$false

    $checks = @(
        @{ path=(Join-Path $install "YouTolmach.exe"); expected="new-app-v0.5.1" },
        @{ path=(Join-Path $install "Tools\new-tool.txt"); expected="new-tool-v2" },
        @{ path=(Join-Path $install "Output\keep.txt"); expected="user-output" },
        @{ path=(Join-Path $install "Logs\keep.log"); expected="user-log" },
        @{ path=(Join-Path $install "Settings\keep.json"); expected="user-settings" }
    )
    foreach ($check in $checks) {
        if (-not (Test-Path -LiteralPath $check.path -PathType Leaf)) { throw "Expected file missing: $($check.path)" }
        if ([IO.File]::ReadAllText($check.path) -ne $check.expected) { throw "Content mismatch: $($check.path)" }
    }
    if ([IO.File]::ReadAllText($oldToolPath) -ne "old-tool") {
        throw "Interrupted transaction was not automatically rolled back before applying the new update."
    }
    $recoveryJournal = [IO.File]::ReadAllText((Join-Path $interruptedRoot "transaction.json")) | ConvertFrom-Json
    if ([string]$recoveryJournal.status -ne "rolledBack") {
        throw "Interrupted transaction journal was not marked rolledBack."
    }
    $backupAppMatches = @(Get-ChildItem -LiteralPath (Join-Path $install ".YouTolmach_Update") -Filter "YouTolmach.exe" -File -Recurse |
        Where-Object { $_.FullName -match '[\\/]backup[\\/]YouTolmach\.exe
    Write-Host ""
    Write-Host "LOCAL UPDATE TEST PASSED" -ForegroundColor Green
    Write-Host "Existing application file replaced; new file installed; Output, Logs and Settings preserved."
    Write-Host "Backup of the replaced application file retained."
    Write-Host "Interrupted transaction recovered automatically before the new update."
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
 })
    if ($backupAppMatches.Count -eq 0) { throw "Updater did not retain transaction backup." }
    $backupApp = $backupAppMatches[0].FullName
    if ([IO.File]::ReadAllText($backupApp) -ne "old-app") {
        throw "Previous application file was not backed up."
    }
    Write-Host ""
    Write-Host "LOCAL UPDATE TEST PASSED" -ForegroundColor Green
    Write-Host "Existing application file replaced; new file installed; Output, Logs and Settings preserved."
    Write-Host "Backup of the replaced application file retained."
    Write-Host "Interrupted transaction recovered automatically before the new update."
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
