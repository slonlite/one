[CmdletBinding()]
param(
    [string]$PrivateKeyPath = (Join-Path $env:USERPROFILE "Documents\\YouTolmachSigning\\private-key.xml")
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

$bootstrapper = $PSScriptRoot
$generator = Join-Path $bootstrapper "GENERATE_UPDATE_MANIFEST.ps1"
$updater = Join-Path $bootstrapper "UPDATE_PORTABLE.ps1"
foreach ($required in @($generator,$updater)) {
    if (-not (Test-Path -LiteralPath $required -PathType Leaf)) { throw "Required script missing: $required" }
}
if (-not (Test-Path -LiteralPath $PrivateKeyPath -PathType Leaf)) { throw "RSA private key not found: $PrivateKeyPath" }
function New-TestSignature([string]$Manifest,[string]$SignaturePath) {
    $rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    try {
        $rsa.FromXmlString([IO.File]::ReadAllText($PrivateKeyPath))
        $oid = [Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
        $bytes = [IO.File]::ReadAllBytes($Manifest)
        $sig = $rsa.SignData($bytes,$oid)
        if (-not $rsa.VerifyData($bytes,$oid,$sig)) { throw "Test manifest signature self-check failed." }
        [IO.File]::WriteAllText($SignaturePath,[Convert]::ToBase64String($sig),(New-Object Text.ASCIIEncoding))
    } finally { $rsa.Dispose() }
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
    $manifestSignature = $manifestPath + ".sig"
    New-TestSignature $manifestPath $manifestSignature

    & $updater -InstallDirectory $install -ManifestPath $manifestPath -ManifestSha256 $manifestHash -ManifestSignaturePath $manifestSignature -PackageDirectory $packages -Confirm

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
        Where-Object { $_.FullName -match '[\\/]backup[\\/]YouTolmach\.exe$' })
    if ($backupAppMatches.Count -eq 0) { throw "Updater did not retain transaction backup." }
    $backupApp = $backupAppMatches[0].FullName
    if ([IO.File]::ReadAllText($backupApp) -ne "old-app") {
        throw "Previous application file was not backed up."
    }
    # Проверяем автоматический откат при реальной ошибке во время применения файлов.
    $rollbackInstall = Join-Path $testRoot "RollbackInstalled"
    $rollbackPackages = Join-Path $testRoot "RollbackPackages"
    [IO.Directory]::CreateDirectory($rollbackInstall) | Out-Null
    [IO.Directory]::CreateDirectory($rollbackPackages) | Out-Null
    [IO.File]::WriteAllText((Join-Path $rollbackInstall "YouTolmach.exe"),"rollback-old-app")
    $collisionDirectory = Join-Path $rollbackInstall "zz-blocked\collision.dat"
    [IO.Directory]::CreateDirectory($collisionDirectory) | Out-Null

    $rollbackNewApp = Join-Path $testRoot "rollback-new-app.exe"
    $rollbackCollision = Join-Path $testRoot "rollback-collision.dat"
    [IO.File]::WriteAllText($rollbackNewApp,"rollback-new-app")
    [IO.File]::WriteAllText($rollbackCollision,"this-file-must-not-install")
    $rollbackZip = Join-Path $rollbackPackages "app-core.zip"
    $rollbackArchive = [IO.Compression.ZipFile]::Open($rollbackZip,[IO.Compression.ZipArchiveMode]::Create)
    try {
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($rollbackArchive,$rollbackNewApp,"YouTolmach.exe",[IO.Compression.CompressionLevel]::Optimal) | Out-Null
        [IO.Compression.ZipFileExtensions]::CreateEntryFromFile($rollbackArchive,$rollbackCollision,"zz-blocked/collision.dat",[IO.Compression.CompressionLevel]::Optimal) | Out-Null
    } finally { $rollbackArchive.Dispose() }

    $rollbackManifest = Join-Path $testRoot "rollback-manifest.update.json"
    & $generator -PackageDirectory $rollbackPackages -ReleaseVersion "0.5.1-rollback-test" -OutputPath $rollbackManifest
    $rollbackManifestHash = (Get-FileHash -LiteralPath $rollbackManifest -Algorithm SHA256).Hash
    $rollbackSignature = $rollbackManifest + ".sig"
    New-TestSignature $rollbackManifest $rollbackSignature
    $rollbackErrorObserved = $false
    try {
        & $updater -InstallDirectory $rollbackInstall -ManifestPath $rollbackManifest -ManifestSha256 $rollbackManifestHash -ManifestSignaturePath $rollbackSignature -PackageDirectory $rollbackPackages -Confirm:$false
    } catch {
        $rollbackErrorObserved = $true
        Write-Host ("Ожидаемая ошибка применения поймана: {0}" -f $_.Exception.Message)
    }
    if (-not $rollbackErrorObserved) { throw "Fault-injection update unexpectedly succeeded; rollback was not exercised." }
    if ([IO.File]::ReadAllText((Join-Path $rollbackInstall "YouTolmach.exe")) -ne "rollback-old-app") {
        throw "Automatic rollback failed: the original application executable was not restored."
    }
    $rollbackJournals = @(Get-ChildItem -LiteralPath (Join-Path $rollbackInstall ".YouTolmach_Update") -Filter "transaction.json" -File -Recurse)
    if ($rollbackJournals.Count -ne 1) { throw "Expected exactly one rollback transaction journal." }
    $rollbackJournal = [IO.File]::ReadAllText($rollbackJournals[0].FullName) | ConvertFrom-Json
    if ([string]$rollbackJournal.status -ne "rolledBack") {
        throw "Failed update transaction was not marked rolledBack."
    }

    Write-Host ""
    Write-Host "LOCAL UPDATE TEST PASSED" -ForegroundColor Green
    Write-Host "Existing application file replaced; new file installed; Output, Logs and Settings preserved."
    Write-Host "Backup of the replaced application file retained."
    Write-Host "Interrupted transaction recovered automatically before the new update."
    Write-Host "Automatic rollback after an in-progress update failure verified."
} finally {
    if (Test-Path -LiteralPath $testRoot) {
        Remove-Item -LiteralPath $testRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}
