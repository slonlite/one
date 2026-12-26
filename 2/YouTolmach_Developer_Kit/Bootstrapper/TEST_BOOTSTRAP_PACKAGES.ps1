[CmdletBinding()]
param(
    [string]$ArtifactsDirectory = (Join-Path $PSScriptRoot "BootstrapArtifacts")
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
        $RelativePath -match ':' ) {
        throw "Unsafe archive path: $RelativePath"
    }
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $dest = [IO.Path]::GetFullPath((Join-Path $Root ($RelativePath.Replace('/','\'))))
    if (-not $dest.StartsWith($rootFull, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Archive path escapes temporary extraction folder: $RelativePath"
    }
    return $dest
}

$manifestPath = Join-Path $ArtifactsDirectory "manifest.generated.json"
if (-not (Test-Path -LiteralPath $manifestPath -PathType Leaf)) {
    throw "manifest.generated.json was not found in: $ArtifactsDirectory"
}
$manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
if ($manifest.product -ne "YouTolmach" -or [int]$manifest.schemaVersion -ne 1) {
    throw "Unsupported manifest."
}
if (@($manifest.packages).Count -ne 5) {
    throw "Expected exactly five base packages."
}

$tempRoot = Join-Path ([IO.Path]::GetTempPath()) ("YouTolmach-Package-Test-" + [Guid]::NewGuid().ToString("N"))
[IO.Directory]::CreateDirectory($tempRoot) | Out-Null
$failed = $false

try {
    $seenAll = @{}
    foreach ($package in @($manifest.packages)) {
        Write-Host ""
        Write-Host ("Checking {0} ..." -f $package.fileName)
        $zipPath = Join-Path $ArtifactsDirectory ([string]$package.fileName)
        if (-not (Test-Path -LiteralPath $zipPath -PathType Leaf)) {
            throw "Package file missing: $zipPath"
        }

        $item = Get-Item -LiteralPath $zipPath
        if ([int64]$item.Length -ne [int64]$package.sizeBytes) {
            throw "Size mismatch: $($package.fileName)"
        }
        $hash = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($hash -ne ([string]$package.sha256).ToLowerInvariant()) {
            throw "SHA-256 mismatch: $($package.fileName)"
        }

        $expected = @{}
        foreach ($relative in @($package.files)) {
            $key = Get-NormalizedKey ([string]$relative)
            if ($expected.ContainsKey($key)) {
                throw "Duplicate manifest path in $($package.id): $relative"
            }
            $expected[$key] = $true
        }

        $archive = [IO.Compression.ZipFile]::OpenRead($zipPath)
        try {
            $actual = @{}
            foreach ($entry in $archive.Entries) {
                if ([string]::IsNullOrEmpty($entry.Name)) { continue }
                $key = Get-NormalizedKey $entry.FullName
                if ($actual.ContainsKey($key)) {
                    throw "Duplicate ZIP entry in $($package.fileName): $($entry.FullName)"
                }
                if (-not $expected.ContainsKey($key)) {
                    throw "Unexpected ZIP entry in $($package.fileName): $($entry.FullName)"
                }
                if ($seenAll.ContainsKey($key)) {
                    throw "File collision between packages: $($entry.FullName)"
                }
                $actual[$key] = $true
                $seenAll[$key] = $true

                $destination = Get-SafeDestination $tempRoot $entry.FullName
                [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
                $sourceStream = $entry.Open()
                $targetStream = [IO.File]::Open($destination, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
                try {
                    $sourceStream.CopyTo($targetStream)
                } finally {
                    $targetStream.Dispose()
                    $sourceStream.Dispose()
                }
            }

            foreach ($key in $expected.Keys) {
                if (-not $actual.ContainsKey($key)) {
                    throw "File listed in manifest but absent from ZIP $($package.fileName): $key"
                }
            }
        } finally {
            $archive.Dispose()
        }

        Write-Host ("[OK] {0}: size, SHA-256, file list and extraction" -f $package.fileName) -ForegroundColor Green
    }

    $required = @(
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
    foreach ($relative in $required) {
        $path = Get-SafeDestination $tempRoot $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) {
            throw "Required runtime file missing after extraction: $relative"
        }
    }

    Write-Host ""
    Write-Host "PACKAGE VALIDATION PASSED" -ForegroundColor Green
    Write-Host "All five archives match the manifest and extracted into a temporary test folder."
    Write-Host "The source archives and manifest were not modified."
    Write-Host "This test does not launch the application or prove runtime operation."
} catch {
    $failed = $true
    Write-Host ""
    Write-Host ("PACKAGE VALIDATION FAILED: " + $_.Exception.Message) -ForegroundColor Red
} finally {
    if (Test-Path -LiteralPath $tempRoot) {
        Remove-Item -LiteralPath $tempRoot -Recurse -Force -ErrorAction SilentlyContinue
    }
}

if ($failed) { exit 1 }
exit 0
