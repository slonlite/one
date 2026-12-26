[CmdletBinding()]
param(
    [string]$ArtifactsDirectory = (Join-Path $PSScriptRoot "BootstrapArtifacts"),
    [string]$InstallDirectory = "D:\YouTolmach_LocalInstall_Test"
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-NormalizedKey([string]$Path) {
    return $Path.Replace('\','/').ToLowerInvariant()
}

function Get-SafeDestination([string]$Root, [string]$RelativePath) {
    if ([string]::IsNullOrWhiteSpace($RelativePath) -or
        [IO.Path]::IsPathRooted($RelativePath) -or
        $RelativePath -match '(^|[\\/])\.\.([\\/]|$)' -or
        $RelativePath -match ':') {
        throw "Unsafe archive path: $RelativePath"
    }
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $dest = [IO.Path]::GetFullPath((Join-Path $Root ($RelativePath.Replace('/','\'))))
    if (-not $dest.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Archive path escapes staging folder: $RelativePath"
    }
    return $dest
}

$manifestPath = Join-Path $ArtifactsDirectory "manifest.generated.json"
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "manifest.generated.json not found: $manifestPath"
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
if ($manifest.product -ne "YouTolmach" -or [int]$manifest.schemaVersion -ne 1) {
    throw "Unsupported manifest."
}
if (@($manifest.packages).Count -ne 5) {
    throw "Expected exactly five packages."
}
if ($manifest.installLayout -ne "Portable") {
    throw "Unsupported install layout."
}

$requiredIds = @("app-core","media-tools","whisper-engine","piper-engine","base-models")
$actualIds = @($manifest.packages | ForEach-Object { [string]$_.id })
foreach ($id in $requiredIds) {
    if ($actualIds -notcontains $id) { throw "Required package is missing from manifest: $id" }
}
$unexpectedIds = @($actualIds | Where-Object { $requiredIds -notcontains $_ })
if ($unexpectedIds.Count -gt 0) { throw "Manifest contains an unexpected package." }

$target = [IO.Path]::GetFullPath($InstallDirectory)
if (Test-Path -LiteralPath $target) {
    throw "Test install folder already exists. Nothing was overwritten: $target"
}
$parent = [IO.Path]::GetDirectoryName($target)
[IO.Directory]::CreateDirectory($parent) | Out-Null
$stage = $target + ".staging-" + [Guid]::NewGuid().ToString("N")
[IO.Directory]::CreateDirectory($stage) | Out-Null
$success = $false

try {
    $seenPaths = @{}
    foreach ($packageId in $requiredIds) {
        $package = $manifest.packages | Where-Object { $_.id -eq $packageId } | Select-Object -First 1
        $fileName = [string]$package.fileName
        if ([string]::IsNullOrWhiteSpace($fileName) -or [IO.Path]::GetFileName($fileName) -ne $fileName) {
            throw "Invalid package filename for $packageId."
        }
        $zipPath = Join-Path $ArtifactsDirectory $fileName
        if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
            throw "Package archive not found: $zipPath"
        }
        $item = Get-Item -LiteralPath $zipPath
        if ([int64]$item.Length -ne [int64]$package.sizeBytes) {
            throw "Size mismatch: $fileName"
        }
        if ([string]$package.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Invalid SHA-256 in manifest: $packageId"
        }
        $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne ([string]$package.sha256).ToLowerInvariant()) {
            throw "SHA-256 mismatch: $fileName"
        }

        $expected = @{}
        foreach ($relative in @($package.files)) {
            $key = Get-NormalizedKey ([string]$relative)
            if ($expected.ContainsKey($key)) { throw "Duplicate path in manifest: $relative" }
            $expected[$key] = $true
        }

        Write-Host ("Verified archive: {0}" -f $fileName) -ForegroundColor Green
        $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
        try {
            $actual = @{}
            foreach ($entry in $archive.Entries) {
                if ([string]::IsNullOrEmpty($entry.Name)) { continue }
                $key = Get-NormalizedKey $entry.FullName
                if (-not $expected.ContainsKey($key)) {
                    throw ("Unexpected file in {0}: {1}" -f $fileName, $entry.FullName)
                }
                if ($actual.ContainsKey($key)) { throw "Duplicate ZIP entry: $($entry.FullName)" }
                if ($seenPaths.ContainsKey($key)) { throw "File collision between packages: $($entry.FullName)" }
                $destination = Get-SafeDestination $stage $entry.FullName
                [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
                $entryStream = $entry.Open()
                $output = [IO.File]::Open($destination, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
                try { $entryStream.CopyTo($output) } finally { $output.Dispose(); $entryStream.Dispose() }
                $actual[$key] = $true
                $seenPaths[$key] = $true
            }
            foreach ($key in $expected.Keys) {
                if (-not $actual.ContainsKey($key)) {
                    throw ("Manifest file missing from {0}: {1}" -f $fileName, $key)
                }
            }
        } finally {
            $archive.Dispose()
        }
        Write-Host ("[OK] {0}: SHA-256 and exact file list" -f $packageId) -ForegroundColor Green
    }

    $requiredFiles = @(
        "YouTolmach.exe",
        "Tools/ffmpeg.exe",
        "Tools/ffprobe.exe",
        "Tools/yt-dlp.exe",
        "Tools/deno.exe",
        "Tools/whisper-cli.exe",
        "Tools/ggml-vulkan.dll",
        "Tools/PiperCpp/piper_exe.exe",
        "Tools/PiperCpp/piper.dll",
        "Tools/PiperCpp/onnxruntime.dll",
        "Models/Whisper/ggml-base.bin",
        "Models/Bergamot/en-ru/config.yml",
        "Models/Bergamot/en-ru/model.enru.intgemm.alphas.bin",
        "Models/Bergamot/en-ru/vocab.enru.spm",
        "Models/Bergamot/en-ru/lex.50.50.enru.s2t.bin",
        "Models/Piper/ru_RU-ruslan-medium.onnx",
        "Models/Piper/ru_RU-ruslan-medium.onnx.json"
    )
    foreach ($relative in $requiredFiles) {
        $path = Get-SafeDestination $stage $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Required runtime file missing after extraction: $relative"
        }
    }

    foreach ($folder in @("Output","Temp","Logs")) {
        [IO.Directory]::CreateDirectory((Join-Path $stage $folder)) | Out-Null
    }

    [IO.Directory]::Move($stage, $target)
    $success = $true
    Write-Host ""
    Write-Host "LOCAL INSTALLATION TEST PASSED" -ForegroundColor Green
    Write-Host "Installed test folder: $target"
    Write-Host "Required runtime files: OK"
    Write-Host "Original ZIP archives and manifest were not modified."
    Write-Host "The application was not launched by this test."
}
finally {
    if (-not $success -and (Test-Path -LiteralPath $stage)) {
        Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue
    }
}
