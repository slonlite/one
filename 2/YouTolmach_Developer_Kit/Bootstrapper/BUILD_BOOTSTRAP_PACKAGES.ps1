param(
    [Parameter(Mandatory = $true)]
    [string]$PortableRoot,
    [string]$OutputDirectory = ".\BootstrapArtifacts"
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = (Resolve-Path -LiteralPath $PortableRoot).Path
$out = [IO.Path]::GetFullPath($OutputDirectory)
[IO.Directory]::CreateDirectory($out) | Out-Null
$groups = [ordered]@{
    "app-core" = @("YouTolmach.exe","YouTolmach_Setup.bat","README_RU.md","CHANGELOG.md","Documentation/ARCHITECTURE_RU.md","Documentation/BUILD_AND_PORTABLE_RU.md","Documentation/TEST_PLAN_RU.md","Documentation/ROADMAP_RU.md","LICENSES/THIRD-PARTY-NOTICES.md")
    "media-tools" = @("Tools/ffmpeg.exe","Tools/ffprobe.exe","Tools/yt-dlp.exe","Tools/deno.exe")
    "whisper-engine" = @("Tools/whisper-cli.exe")
    "piper-engine" = @()
    "base-models" = @(
        "Models/Whisper/ggml-base.bin",
        "Models/Bergamot/en-ru/config.yml",
        "Models/Bergamot/en-ru/model.enru.intgemm.alphas.bin",
        "Models/Bergamot/en-ru/vocab.enru.spm",
        "Models/Bergamot/en-ru/lex.50.50.enru.s2t.bin",
        "Models/Piper/ru_RU-ruslan-medium.onnx",
        "Models/Piper/ru_RU-ruslan-medium.onnx.json"
    )
}
$groups["whisper-engine"] += Get-ChildItem -LiteralPath (Join-Path $root "Tools") -File -Filter "*.dll" |
    ForEach-Object { "Tools/" + $_.Name }
foreach ($folder in @("Scripts","Updater","LICENSES","Tools/TinyASR","Tools/whisper-cpu")) {
    $dir = Join-Path $root $folder
    if (-not (Test-Path -LiteralPath $dir)) { throw "Required folder missing: $folder" }
    $groups["app-core"] += Get-ChildItem -LiteralPath $dir -File -Recurse |
        ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\','/').Replace('\','/') }
}
$piperDir = Join-Path $root "Tools/PiperCpp"
if (Test-Path -LiteralPath $piperDir) {
    $groups["piper-engine"] += Get-ChildItem -LiteralPath $piperDir -File -Recurse |
        ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\','/').Replace('\','/') }
} else {
    foreach ($name in @("piper_exe.exe","piper.dll","onnxruntime.dll","onnxruntime_providers_shared.dll")) {
        if (Test-Path -LiteralPath (Join-Path $root "Tools" $name)) { $groups["piper-engine"] += "Tools/$name" }
    }
    $dataDir = Join-Path $root "Tools/espeak-ng-data"
    if (Test-Path -LiteralPath $dataDir) {
        $groups["piper-engine"] += Get-ChildItem -LiteralPath $dataDir -File -Recurse |
            ForEach-Object { $_.FullName.Substring($root.Length).TrimStart('\','/').Replace('\','/') }
    }
}
$packages = @()
foreach ($id in $groups.Keys) {
    $paths = @($groups[$id] | Select-Object -Unique)
    if ($paths.Count -eq 0) { throw "Package '$id' has no files." }
    $zipPath = Join-Path $out ($id + ".zip")
    if (Test-Path -LiteralPath $zipPath) { Remove-Item -LiteralPath $zipPath -Force }
    $archive = [IO.Compression.ZipFile]::Open($zipPath, [IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($relative in $paths) {
            $source = Join-Path $root ($relative.Replace('/','\'))
            if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { throw "Required file missing for $id : $relative" }
            [IO.Compression.ZipFileExtensions]::CreateEntryFromFile(
                $archive, $source, $relative.Replace('\','/'), [IO.Compression.CompressionLevel]::Optimal
            ) | Out-Null
        }
    } finally { $archive.Dispose() }
    $info = Get-Item -LiteralPath $zipPath
    $sha = (Get-FileHash -LiteralPath $zipPath -Algorithm SHA256).Hash.ToLowerInvariant()
    $packages += [ordered]@{
        id = $id
        fileName = [IO.Path]::GetFileName($zipPath)
        sizeBytes = [int64]$info.Length
        sha256 = $sha
        downloadUrl = ""
        files = $paths
    }
    Write-Host ("{0}: {1:N0} bytes  SHA256 {2}" -f $id, $info.Length, $sha)
}
$manifest = [ordered]@{
    schemaVersion = 1
    product = "YouTolmach"
    appVersion = "0.5.0"
    releaseState = "local-artifacts-not-published"
    generatedUtc = [DateTime]::UtcNow.ToString("o")
    installLayout = "Portable"
    packages = $packages
    notes = @(
        "Fill downloadUrl only after uploading each exact ZIP to a trusted release host.",
        "Do not change sizeBytes or sha256 after upload.",
        "This manifest does not certify third-party licenses or upstream provenance.",
        "Review the whisper-engine package grouping before publishing."
    )
}
$manifestPath = Join-Path $out "manifest.generated.json"
[IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 10), (New-Object System.Text.UTF8Encoding($false)))
Write-Host ""
Write-Host "Packages and manifest created in: $out"
Write-Host "They are NOT installable yet: upload package ZIPs to a trusted release and populate downloadUrl."
