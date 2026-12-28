[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$PackageDirectory,
    [Parameter(Mandatory=$true)][string]$ReleaseVersion,
    [string]$OutputPath = ".\manifest.update.json",
    [string]$ReleaseChannel = "stable"
)
$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-Hash([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Assert-SafeRelative([string]$Path) {
    if ([string]::IsNullOrWhiteSpace($Path) -or $Path -match '^[\\/]' -or
        $Path -match '^[A-Za-z]:' -or $Path.Contains(':') -or
        $Path -match '(^|[\\/])\.\.([\\/]|$)' -or $Path -match '[\x00-\x1f]') {
        throw "Unsafe relative path in ZIP: $Path"
    }
    $normalized = $Path.Replace('\','/')
    $parts = $normalized.Split('/')
    if ($parts -contains '' -or $parts -contains '.') { throw "Invalid ZIP path: $Path" }
    if (@('Output','Logs','Temp','Settings','UserData','Cookies') -contains $parts[0]) {
        throw "ZIP must not contain user-data path: $Path"
    }
    return $normalized
}

$packageRoot = (Resolve-Path -LiteralPath $PackageDirectory).Path
$zipFiles = @(Get-ChildItem -LiteralPath $packageRoot -File -Filter '*.zip' | Sort-Object Name)
if ($zipFiles.Count -eq 0) { throw "No ZIP packages found in $packageRoot" }

$packages = @()
$allPaths = @{}
foreach ($zip in $zipFiles) {
    $id = [IO.Path]::GetFileNameWithoutExtension($zip.Name).ToLowerInvariant()
    if ($id -notmatch '^[a-z0-9][a-z0-9._-]{1,63}$') { throw "Invalid package ID from filename: $($zip.Name)" }
    $fileItems = @()
    $seen = @{}
    $archive = [IO.Compression.ZipFile]::OpenRead($zip.FullName)
    try {
        foreach ($entry in $archive.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $relative = Assert-SafeRelative $entry.FullName
            $key = $relative.ToLowerInvariant()
            if ($seen.ContainsKey($key)) { throw "Duplicate entry in $($zip.Name): $relative" }
            if ($allPaths.ContainsKey($key)) { throw "File collision between packages: $relative" }
            $seen[$key] = $true
            $allPaths[$key] = $true
            $stream = $entry.Open()
            $sha = [Security.Cryptography.SHA256]::Create()
            try {
                $digest = $sha.ComputeHash($stream)
                $hash = ([BitConverter]::ToString($digest)).Replace('-','').ToLowerInvariant()
            } finally { $sha.Dispose(); $stream.Dispose() }
            $fileItems += [ordered]@{
                path = $relative
                sizeBytes = [int64]$entry.Length
                sha256 = $hash
            }
        }
    } finally { $archive.Dispose() }
    if ($fileItems.Count -eq 0) { throw "Package contains no files: $($zip.Name)" }

    $zipHash = Get-Hash $zip.FullName
    $packages += [ordered]@{
        id = $id
        version = $ReleaseVersion
        fileName = $zip.Name
        sizeBytes = [int64]$zip.Length
        sha256 = $zipHash
        files = @($fileItems)
    }
    Write-Host ("{0}: {1} files, {2:N0} bytes, SHA256 {3}" -f $zip.Name,$fileItems.Count,$zip.Length,(Get-Hash $zip.FullName))
}

$manifest = [ordered]@{
    schemaVersion = 1
    product = "YouTolmach"
    releaseVersion = $ReleaseVersion
    releaseChannel = $ReleaseChannel
    publishedAt = [DateTime]::UtcNow.ToString("o")
    packages = @($packages)
    notes = @(
        "Generated from local ZIP archives. Review package membership and license compliance before release.",
        "This manifest is not digitally signed. Pin its SHA-256 in the updater until signature verification is implemented.",
        "Only package files are updated. Files absent from the new manifest are not deleted."
    )
}
$out = [IO.Path]::GetFullPath($OutputPath)
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out)) | Out-Null
$json = $manifest | ConvertTo-Json -Depth 12
[IO.File]::WriteAllText($out,$json,(New-Object System.Text.UTF8Encoding($false)))
Write-Host ""
Write-Host "Update manifest created: $out"
Write-Host ("Packages: {0}; files: {1}" -f $packages.Count,$allPaths.Count)
Write-Host ("Manifest SHA-256: {0}" -f (Get-Hash $out))
Write-Host "This is a local test manifest. Do not publish without review and a trusted signature/pinned hash."
