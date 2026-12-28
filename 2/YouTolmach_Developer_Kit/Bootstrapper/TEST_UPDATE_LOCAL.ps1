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
    if ($LASTEXITCODE -ne 0) { throw "Manifest generator returned non-zero exit code." }
    $manifestHash = (Get-FileHash -LiteralPath $manifestPath -Algorithm SHA256).Hash

    & $updater -InstallDirectory $install -ManifestPath $manifestPath -ManifestSha256 $manifestHash -PackageDirectory $packages -Confirm:$false
    if ($LASTEXITCODE -ne 0) { throw "Updater returned non-zero exit code." }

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
    $backupDirs = @(Get-ChildItem -LiteralPath (Join-Path $install ".YouTolmach_Update") -Directory)
    if ($backupDirs.Count -eq 0) { throw "Updater did not retain transaction backup." }
    $backupApp = Join-Path $backupDirs[0].FullName "backup\YouTolmach.exe"
    if (-not (Test-Path -LiteralPath $backupApp -PathType Leaf) -or [IO.File]::ReadAllText($backupApp) -ne "old-app") {
        throw "Previous application file was not backed up."
    }
    Write-Host ""
    Write-Host "LOCAL UPDATE TEST PASSED" -ForegroundColor Green
    Write-Host "Existing application file replaced; new file installed; Output, Logs and Settings preserved."
    Write-Host "Backup of the replaced application file retained."
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
