[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$kitRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$repoRoot = Split-Path -Parent $kitRoot
$sourceRoot = Join-Path $repoRoot 'YouTolmach_v0.05_SOURCE_UPDATED'
$outRoot = Join-Path $repoRoot 'YouTolmach_Developer_Kit_Build'
$zipPath = Join-Path $repoRoot 'YouTolmach_Developer_Kit_Build.zip'

Write-Host 'YouTolmach Developer Kit' -ForegroundColor Cyan
Write-Host ('Source: ' + $sourceRoot)

if (-not (Test-Path (Join-Path $sourceRoot 'YouTolmach.csproj'))) {
    throw 'Required sibling folder YouTolmach_v0.05_SOURCE_UPDATED with YouTolmach.csproj was not found. Download both folders from 2/ and keep them side by side.'
}

$requiredDocs = @(
    'README_RU.md',
    'Documentation\\ARCHITECTURE_RU.md',
    'Documentation\\BUILD_AND_PORTABLE_RU.md',
    'Documentation\\TEST_PLAN_RU.md',
    'Documentation\\ROADMAP_RU.md',
    'LICENSES\\THIRD-PARTY-NOTICES.md',
    'Bootstrapper\\README_RU.md',
    'Bootstrapper\\INSTALL.bat',
    'Bootstrapper\\INSTALL_LOCAL.bat',
    'Bootstrapper\\BUILD_BOOTSTRAP_PACKAGES.ps1',
    'Bootstrapper\\GENERATE_RUNTIME_INVENTORY.ps1',
    'Bootstrapper\\BUILD_BOOTSTRAP_PACKAGES.bat',
    'Bootstrapper\\INSTALL_PORTABLE.ps1',
    'Bootstrapper\\TEST_BOOTSTRAP_PACKAGES.ps1',
    'Bootstrapper\\INSTALL_FROM_LOCAL_PACKAGES.ps1'
)
foreach ($relative in $requiredDocs) {
    if (-not (Test-Path (Join-Path $kitRoot $relative))) {
        throw ('Required document was not found: ' + $relative)
    }
}

if (Test-Path $outRoot) { Remove-Item $outRoot -Recurse -Force }
if (Test-Path $zipPath) { Remove-Item $zipPath -Force }
New-Item -ItemType Directory -Path $outRoot | Out-Null

$docsTarget = Join-Path $outRoot 'Documentation'
$licensesTarget = Join-Path $outRoot 'LICENSES'
$bootstrapperTarget = Join-Path $outRoot 'Bootstrapper'
New-Item -ItemType Directory -Path $docsTarget -Force | Out-Null
New-Item -ItemType Directory -Path $licensesTarget -Force | Out-Null
New-Item -ItemType Directory -Path $bootstrapperTarget -Force | Out-Null

Copy-Item (Join-Path $kitRoot 'README_RU.md') $outRoot
Copy-Item (Join-Path $kitRoot 'Documentation\\*') $docsTarget -Recurse -Force
Copy-Item (Join-Path $kitRoot 'LICENSES\\*') $licensesTarget -Recurse -Force
Copy-Item (Join-Path $kitRoot 'Bootstrapper\\*') $bootstrapperTarget -Recurse -Force

$sourceTarget = Join-Path $outRoot 'Source'
New-Item -ItemType Directory -Path $sourceTarget -Force | Out-Null
Get-ChildItem $sourceRoot -Force | Where-Object {
    $_.Name -notin @('bin','obj','Publish','Portable','Portable.new','YouTolmach_Portable','Output','Temp','Logs','Tools','Models','.vs')
} | ForEach-Object {
    Copy-Item $_.FullName $sourceTarget -Recurse -Force
}

$buildInfo = @(
    'YouTolmach Developer Kit',
    ('Created: ' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')),
    ('Source folder: ' + $sourceRoot),
    'This package contains source and documentation only.',
    'It does not contain runtime payload, model weights, a built application, or a Portable ZIP.'
)
[IO.File]::WriteAllLines((Join-Path $outRoot 'PACKAGE_INFO.txt'), $buildInfo, (New-Object System.Text.UTF8Encoding($false)))

Add-Type -AssemblyName System.IO.Compression.FileSystem
[IO.Compression.ZipFile]::CreateFromDirectory($outRoot, $zipPath, [IO.Compression.CompressionLevel]::Optimal, $false)

$hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash
$length = (Get-Item -LiteralPath $zipPath).Length
Write-Host ''
Write-Host 'PACKAGE COMPLETE' -ForegroundColor Green
Write-Host ('Folder: ' + $outRoot)
Write-Host ('ZIP:    ' + $zipPath)
Write-Host ('Size:   ' + $length + ' bytes')
Write-Host ('SHA256: ' + $hash)
Write-Host ''
Write-Host 'NOTE: This is a source and documentation package, not the Portable runtime package.'
