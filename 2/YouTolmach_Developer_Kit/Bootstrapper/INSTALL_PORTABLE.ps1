[CmdletBinding(DefaultParameterSetName = "Url")]
param(
    [Parameter(Mandatory = $true, ParameterSetName = "Url")]
    [string]$ManifestUrl,
    [Parameter(Mandatory = $true, ParameterSetName = "File")]
    [string]$ManifestPath,
    [Parameter(Mandatory = $true)]
    [ValidatePattern('^[A-Fa-f0-9]{64}$')]
    [string]$ManifestSha256,
    [string]$InstallDirectory = (Join-Path $PSScriptRoot "YouTolmach_Portable")
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-Sha256([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}

function Assert-UnderRoot([string]$Root, [string]$RelativePath) {
    if ([string]::IsNullOrWhiteSpace($RelativePath) -or
        [IO.Path]::IsPathRooted($RelativePath) -or
        $RelativePath -match '(^|[\\/])\.\.([\\/]|$)' -or
        $RelativePath -match '^[A-Za-z]:' -or $RelativePath -match '[:]') {
        throw "Unsafe archive path rejected: $RelativePath"
    }
    $fullRoot = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $fullPath = [IO.Path]::GetFullPath((Join-Path $Root ($RelativePath.Replace('/','\'))))
    if (-not $fullPath.StartsWith($fullRoot, [StringComparison]::OrdinalIgnoreCase)) {
        throw "Archive path escapes installation directory: $RelativePath"
    }
    return $fullPath
}

function Get-ManifestBytes {
    if ($PSCmdlet.ParameterSetName -eq "File") {
        $path = (Resolve-Path -LiteralPath $ManifestPath).Path
        return [IO.File]::ReadAllBytes($path)
    }
    $uri = [Uri]$ManifestUrl
    if ($uri.Scheme -ne "https" -or $uri.Host -ne "raw.githubusercontent.com") {
        throw "Manifest URL must use HTTPS on raw.githubusercontent.com (pin an immutable commit URL)."
    }
    $wc = New-Object Net.WebClient
    try { return $wc.DownloadData($uri) } finally { $wc.Dispose() }
}

function Download-VerifiedPackage($Package, [string]$DownloadRoot) {
    if ([string]::IsNullOrWhiteSpace([string]$Package.downloadUrl)) {
        throw "Package '$($Package.id)' has no published downloadUrl."
    }
    $uri = [Uri]$Package.downloadUrl
    if ($uri.Scheme -ne "https" -or $uri.Host -ne "github.com") {
        throw "Package '$($Package.id)' must use a GitHub HTTPS Release asset URL."
    }
    if ([int64]$Package.sizeBytes -le 0 -or [string]$Package.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
        throw "Package '$($Package.id)' has an invalid size or SHA-256."
    }

    $name = [IO.Path]::GetFileName([string]$Package.fileName)
    if ([string]::IsNullOrWhiteSpace($name) -or $name -ne [string]$Package.fileName) {
        throw "Invalid package fileName for '$($Package.id)'."
    }
    $final = Join-Path $DownloadRoot $name
    $part = $final + ".part"

    if (Test-Path -LiteralPath $final) {
        if ((Get-Item -LiteralPath $final).Length -eq [int64]$Package.sizeBytes -and
            (Get-Sha256 $final) -eq ([string]$Package.sha256).ToLowerInvariant()) {
            Write-Host "Already downloaded and verified: $name"
            return $final
        }
        Remove-Item -LiteralPath $final -Force
    }

    $existing = if (Test-Path -LiteralPath $part) { [int64](Get-Item -LiteralPath $part).Length } else { 0L }
    if ($existing -ge [int64]$Package.sizeBytes) { Remove-Item -LiteralPath $part -Force; $existing = 0L }
    $request = [Net.HttpWebRequest]::Create($uri)
    $request.Method = "GET"
    $request.AllowAutoRedirect = $true
    $request.Timeout = 300000
    $request.ReadWriteTimeout = 300000
    $request.UserAgent = "YouTolmach-Bootstrapper/1.0"
    if ($existing -gt 0) { $request.AddRange($existing) }

    $response = $null
    try {
        $response = $request.GetResponse()
        $status = [int]$response.StatusCode
        $append = $existing -gt 0 -and $status -eq 206 -and $response.Headers["Content-Range"] -and $response.Headers["Content-Range"].StartsWith("bytes $existing-", [StringComparison]::OrdinalIgnoreCase)
        if (-not $append) { $existing = 0L }
        if ($response.ResponseUri.Host -notin @('github.com','release-assets.githubusercontent.com','objects.githubusercontent.com')) {
            throw "Unexpected redirected download host: $($response.ResponseUri.Host)"
        }
        $inputStream = $response.GetResponseStream()
        $mode = if ($append) { [IO.FileMode]::Append } else { [IO.FileMode]::Create }
        $output = [IO.File]::Open($part, $mode, [IO.FileAccess]::Write, [IO.FileShare]::None)
        try {
            $buffer = New-Object byte[] 131072
            $received = 0L
            while (($read = $inputStream.Read($buffer, 0, $buffer.Length)) -gt 0) {
                $output.Write($buffer, 0, $read)
                $received += $read
                $totalNow = $existing + $received
                $pct = [Math]::Min(99, [Math]::Floor(100.0 * $totalNow / [int64]$Package.sizeBytes))
                Write-Progress -Activity ('Downloading ' + $name) -Status ($totalNow.ToString('N0') + ' / ' + ([int64]$Package.sizeBytes).ToString('N0') + ' bytes') -PercentComplete $pct
            }
            Write-Progress -Activity ('Downloading ' + $name) -Completed
        } finally {
            $output.Dispose()
            $inputStream.Dispose()
        }
    } catch {
        Write-Warning ("Download interrupted for {0}. Partial data is kept for resume: {1}" -f $name, $_.Exception.Message)
        throw
    } finally {
        if ($response) { $response.Dispose() }
    }

    $actualLength = [int64](Get-Item -LiteralPath $part).Length
    if ($actualLength -ne [int64]$Package.sizeBytes) {
        throw "Size mismatch for $name. Expected $($Package.sizeBytes), got $actualLength. Partial file kept for resume."
    }
    if ((Get-Sha256 $part) -ne ([string]$Package.sha256).ToLowerInvariant()) {
        Remove-Item -LiteralPath $part -Force
        throw "SHA-256 mismatch for $name. The downloaded file was rejected and deleted."
    }
    Move-Item -LiteralPath $part -Destination $final -Force
    Write-Host "Verified: $name"
    return $final
}

function Expand-VerifiedPackage([string]$ZipPath, $Package, [string]$StageRoot, [hashtable]$SeenPaths) {
    $expected = @{}
    foreach ($item in @($Package.files)) {
        $relative = if ($item -is [string]) { [string]$item } else { [string]$item.path }
        if ([string]::IsNullOrWhiteSpace($relative)) { throw "Invalid file entry in manifest package $($Package.id)." }
        $key = $relative.Replace('\','/').ToLowerInvariant()
        if ($expected.ContainsKey($key)) { throw "Duplicate path in manifest package $($Package.id): $relative" }
        $expected[$key] = $item
    }

    $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $actual = @{}
        foreach ($entry in $archive.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $key = $entry.FullName.Replace('\','/').ToLowerInvariant()
            if (-not $expected.ContainsKey($key)) {
                throw "Unexpected file in package $($Package.id): $($entry.FullName)"
            }
            if ($SeenPaths.ContainsKey($key)) { throw "Package collision: $($entry.FullName)" }
            $SeenPaths[$key] = $true
            $destination = Assert-UnderRoot $StageRoot $entry.FullName
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
            $sourceStream = $entry.Open()
            $targetStream = [IO.File]::Open($destination, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None)
            try { $sourceStream.CopyTo($targetStream) } finally { $targetStream.Dispose(); $sourceStream.Dispose() }

            $spec = $expected[$key]
            if ($spec -isnot [string]) {
                $actualLength = [int64](Get-Item -LiteralPath $destination).Length
                if ($null -ne $spec.sizeBytes -and $actualLength -ne [int64]$spec.sizeBytes) {
                    throw "Extracted file size mismatch: $($entry.FullName)"
                }
                if ($spec.sha256 -and (Get-Sha256 $destination) -ne ([string]$spec.sha256).ToLowerInvariant()) {
                    throw "Extracted file SHA-256 mismatch: $($entry.FullName)"
                }
            }
            $actual[$key] = $true
        }
        foreach ($key in $expected.Keys) {
            if (-not $actual.ContainsKey($key)) { throw "Package $($Package.id) is missing expected file: $key" }
        }
    } finally { $archive.Dispose() }
}

function Install-VCRuntime {
    # whisper-cli и piper_exe требуют эти DLL, на свежей Windows их нет.
    $needed = 'msvcp140.dll','msvcp140_1.dll','vcruntime140.dll','vcruntime140_1.dll','vcomp140.dll'
    if (-not ($needed | Where-Object { -not (Test-Path -LiteralPath (Join-Path ([Environment]::SystemDirectory) $_)) })) { return }
    Write-Host "Устанавливаю Microsoft Visual C++ Redistributable (потребуется подтверждение администратора)..."
    $setup = Join-Path ([IO.Path]::GetTempPath()) ("vc_redist-" + [Guid]::NewGuid().ToString("N") + ".exe")
    try {
        Invoke-WebRequest -Uri 'https://aka.ms/vs/17/release/vc_redist.x64.exe' -OutFile $setup -UseBasicParsing
        $signature = Get-AuthenticodeSignature -LiteralPath $setup
        if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'O=Microsoft Corporation') {
            throw "Подпись vc_redist недействительна."
        }
        $process = Start-Process -FilePath $setup -ArgumentList '/install','/passive','/norestart' -Verb RunAs -Wait -PassThru
        if ($process.ExitCode -notin 0,1638,3010) { throw "vc_redist завершился с кодом $($process.ExitCode)" }
    } finally {
        if (Test-Path -LiteralPath $setup) { Remove-Item -LiteralPath $setup -Force }
    }
}

Write-Host "YouTolmach Portable Bootstrapper"
$manifestBytes = Get-ManifestBytes
$manifestFile = Join-Path ([IO.Path]::GetTempPath()) ("ytm-manifest-" + [Guid]::NewGuid().ToString("N") + ".json")
try {
    [IO.File]::WriteAllBytes($manifestFile, $manifestBytes)
    if ((Get-Sha256 $manifestFile) -ne $ManifestSha256.ToLowerInvariant()) {
        throw "Manifest SHA-256 mismatch. Installation stopped."
    }
    $manifest = [IO.File]::ReadAllText($manifestFile, [Text.Encoding]::UTF8) | ConvertFrom-Json
} finally {
    if (Test-Path -LiteralPath $manifestFile) { Remove-Item -LiteralPath $manifestFile -Force }
}

if ([int]$manifest.schemaVersion -ne 1 -or $manifest.product -ne "YouTolmach") {
    throw "Unsupported or invalid manifest."
}
if ($manifest.releaseState -ne "ready") {
    throw "This manifest is not marked ready. No files were installed."
}
if (-not $manifest.packages -or @($manifest.packages).Count -lt 5) {
    throw "Manifest does not contain the complete base package set."
}

$target = [IO.Path]::GetFullPath($InstallDirectory)
if (Test-Path -LiteralPath $target) {
    throw "Install folder already exists. Choose a new empty path to protect existing files and user data: $target"
}
$parent = [IO.Path]::GetDirectoryName($target)
[IO.Directory]::CreateDirectory($parent) | Out-Null
$downloadRoot = Join-Path $parent ".YouTolmach_Downloads"
$stageRoot = $target + ".staging-" + [Guid]::NewGuid().ToString("N")
[IO.Directory]::CreateDirectory($downloadRoot) | Out-Null
[IO.Directory]::CreateDirectory($stageRoot) | Out-Null

try {
    $seen = @{}
    foreach ($package in @($manifest.packages)) {
        Write-Host ""
        Write-Host ("Downloading package: {0}" -f $package.id)
        $zip = Download-VerifiedPackage $package $downloadRoot
        Expand-VerifiedPackage $zip $package $stageRoot $seen
    }

    $required = @(
        "YouTolmach.exe",
        "Tools/ffmpeg.exe",
        "Tools/ffprobe.exe",
        "Tools/yt-dlp.exe",
        "Tools/deno.exe",
        "Tools/whisper-cli.exe",
        "Tools/PiperCpp/piper_exe.exe",
        "Models/Whisper/ggml-base.bin",
        "Models/Bergamot/en-ru/config.yml",
        "Models/Piper/ru_RU-ruslan-medium.onnx",
        "Models/Piper/ru_RU-ruslan-medium.onnx.json"
    )
    foreach ($relative in $required) {
        $path = Assert-UnderRoot $stageRoot $relative
        if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { throw "Required runtime file missing: $relative" }
    }
    foreach ($folder in @("Output","Temp","Logs")) {
        [IO.Directory]::CreateDirectory((Join-Path $stageRoot $folder)) | Out-Null
    }
    Move-Item -LiteralPath $stageRoot -Destination $target
    Remove-Item -LiteralPath $downloadRoot -Recurse -Force -ErrorAction SilentlyContinue
    try { Install-VCRuntime } catch {
        Write-Warning ("Visual C++ Redistributable не установлен: {0} Установите вручную: https://aka.ms/vs/17/release/vc_redist.x64.exe" -f $_.Exception.Message)
    }
    Write-Host ""
    Write-Host "INSTALLATION COMPLETE" -ForegroundColor Green
    Write-Host "Folder: $target"
    Write-Host "Start:  $target\YouTolmach.exe"
} catch {
    if (Test-Path -LiteralPath $stageRoot) { Remove-Item -LiteralPath $stageRoot -Recurse -Force -ErrorAction SilentlyContinue }
    throw
}
