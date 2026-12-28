[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact="High")]
param(
    [Parameter(Mandatory=$true)][string]$InstallDirectory,
    [Parameter(Mandatory=$true)][ValidatePattern('^https://')][string]$ManifestUrl,
    [Parameter(Mandatory=$true)][ValidatePattern('^[A-Fa-f0-9]{64}
    [string]$CacheDirectory = (Join-Path $env:LOCALAPPDATA 'YouTolmach\\UpdateCache')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Get-Hash([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Assert-TrustedHttpsUrl([string]$Value) {
    $uri = $null
    if (-not [Uri]::TryCreate($Value,[UriKind]::Absolute,[ref]$uri)) { throw "Invalid download URL." }
    if ($uri.Scheme -ne 'https' -or -not [string]::IsNullOrEmpty($uri.UserInfo)) { throw "Only credential-free HTTPS URLs are allowed." }
    $allowed = @('github.com','raw.githubusercontent.com','objects.githubusercontent.com','release-assets.githubusercontent.com')
    if ($allowed -notcontains $uri.DnsSafeHost.ToLowerInvariant()) { throw "Download host is not allow-listed: $($uri.DnsSafeHost)" }
    return $uri
}
function Get-Download([string]$Url,[string]$Destination) {
    $uri = Assert-TrustedHttpsUrl $Url
    Invoke-WebRequest -UseBasicParsing -Uri $uri.AbsoluteUri -OutFile $Destination -TimeoutSec 900
    if (-not (Test-Path -LiteralPath $Destination -PathType Leaf)) { throw "Download did not create a file." }
}

$root = [IO.Path]::GetFullPath($InstallDirectory)
if (-not (Test-Path -LiteralPath $root -PathType Container) -or
    -not (Test-Path -LiteralPath (Join-Path $root 'YouTolmach.exe') -PathType Leaf)) {
    throw "InstallDirectory is not an existing YouTolmach installation."
}
if (Get-Process -Name 'YouTolmach' -ErrorAction SilentlyContinue) {
    throw "Close YouTolmach before updating."
}
$updater = Join-Path $PSScriptRoot 'UPDATE_PORTABLE.ps1'
if (-not (Test-Path -LiteralPath $updater -PathType Leaf)) { throw "UPDATE_PORTABLE.ps1 is missing beside this script." }

$manifestUri = Assert-TrustedHttpsUrl $ManifestUrl
$signatureUri = Assert-TrustedHttpsUrl $ManifestSignatureUrl
[IO.Directory]::CreateDirectory($CacheDirectory) | Out-Null
$work = Join-Path ([IO.Path]::GetFullPath($CacheDirectory)) ([Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($work) | Out-Null
$manifestPath = Join-Path $work 'manifest.update.json'
$signaturePath = Join-Path $work 'manifest.update.json.sig'
$packageDirectory = Join-Path $work 'packages'
[IO.Directory]::CreateDirectory($packageDirectory) | Out-Null

try {
    Write-Host 'Downloading update manifest...'
    Get-Download $manifestUri.AbsoluteUri $manifestPath
    if ((Get-Hash $manifestPath) -ne $ManifestSha256.ToLowerInvariant()) {
        throw 'Manifest SHA-256 mismatch. No package will be installed.'
    }
    Get-Download $signatureUri.AbsoluteUri $signaturePath
    $signatureText = [IO.File]::ReadAllText($signaturePath,[Text.Encoding]::ASCII).Trim()
    try { $signatureBytes = [Convert]::FromBase64String($signatureText) } catch { throw 'Manifest signature is not valid Base64.' }
    $publicKeyXml = '<RSAKeyValue><Modulus>oat2lvRQlL3LGuCKu6J7tCekz3D9PX6U9gsNweKUDTYgW0vHo70o+mBEZ7X59R/tCLsJEi4ReqeBCQSPNX9dl+hdQFuRBYsmMm7+j8wY5OkfZqzYpzPPlGOnMv7mSx8bcPT9Z9oa5WuVcbDokWVAkIOADbhpQ+MQZHyqHagx33MMX7kzX/VYQ9pZs6JpmJuz3HMs1Y6ZJhSIGwKltYLNByCej+FoYaIxHUl625v93Jxa+ugGjcYBF4Z3Wk1PnZF4VqB0a9ML27P6W+TZ5d90tfcqVMQGhoNIYHLTg0j+dtRmxA85Q1DnPWRn0xe0jNiAMwiNTnt1VyBbhryFfnRjsEdqCZt4Q0A00T+IF6RldXQdwbYCF1pp7U7/2kX2pw2CswTG3ESrOgJL1IqYuztJlTzCM4Zza4pMzMyZ+pkHY09mgDzth4JCA4VFI7V+zDCfO0BoYiJ7r+QXoPrUnVsJS4Nr5RNp81GicdnebXa67MpZiRBZac+C2zWcjCMKSZzp</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>'
    $verifier = New-Object System.Security.Cryptography.RSACryptoServiceProvider
    try {
        $verifier.FromXmlString($publicKeyXml)
        $oid = [Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
        if (-not $verifier.VerifyData([IO.File]::ReadAllBytes($manifestPath),$oid,$signatureBytes)) {
            throw 'Manifest RSA signature is invalid. No package will be installed.'
        }
    } finally { $verifier.Dispose() }
    Write-Host 'Manifest RSA signature verified.'
    $manifest = [IO.File]::ReadAllText($manifestPath,[Text.Encoding]::UTF8) | ConvertFrom-Json
    if ([int]$manifest.schemaVersion -ne 1 -or [string]$manifest.product -ne 'YouTolmach' -or
        [string]::IsNullOrWhiteSpace([string]$manifest.releaseVersion) -or @($manifest.packages).Count -eq 0) {
        throw 'Unsupported or incomplete update manifest.'
    }

    $seenNames = @{}
    foreach ($package in @($manifest.packages)) {
        $name = [string]$package.fileName
        if ([string]::IsNullOrWhiteSpace($name) -or $name -ne [IO.Path]::GetFileName($name) -or
            [IO.Path]::GetExtension($name).ToLowerInvariant() -ne '.zip' -or
            $seenNames.ContainsKey($name.ToLowerInvariant())) {
            throw 'Manifest contains an invalid or duplicate package filename.'
        }
        $seenNames[$name.ToLowerInvariant()] = $true
        if ([int64]$package.sizeBytes -le 0 -or [string]$package.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Invalid size or SHA-256 for package $name."
        }
        if ([string]::IsNullOrWhiteSpace([string]$package.downloadUrl)) {
            throw "Manifest has no downloadUrl for package $name."
        }
        $downloadUri = Assert-TrustedHttpsUrl ([string]$package.downloadUrl)
        $destination = Join-Path $packageDirectory $name
        Write-Host ("Downloading {0} ({1:N0} bytes)..." -f $name,[int64]$package.sizeBytes)
        Get-Download $downloadUri.AbsoluteUri $destination
        if ((Get-Item -LiteralPath $destination).Length -ne [int64]$package.sizeBytes) {
            throw "Package size mismatch: $name"
        }
        if ((Get-Hash $destination) -ne ([string]$package.sha256).ToLowerInvariant()) {
            throw "Package SHA-256 mismatch: $name"
        }
        Write-Host ("Verified: {0}" -f $name)
    }

    $summary = "Install YouTolmach $($manifest.releaseVersion); verified packages: $(@($manifest.packages).Count)."
    if (-not $PSCmdlet.ShouldProcess($root,$summary)) { return }
    & $updater -InstallDirectory $root -ManifestPath $manifestPath -ManifestSha256 $ManifestSha256 -ManifestSignaturePath $signaturePath -PackageDirectory $packageDirectory -Confirm:$false
    if (-not $?) { throw 'Local updater did not complete successfully.' }
    Write-Host 'Online update completed. Download cache retained for diagnostics.'
    Write-Host ("Cache: {0}" -f $work)
} catch {
    Write-Warning ("Online update stopped. No unverified package was passed to the installer. Cache: {0}" -f $work)
    throw
}
)][string]$ManifestSha256,
    [Parameter(Mandatory=$true)][ValidatePattern('^https://')][string]$ManifestSignatureUrl,
    [string]$CacheDirectory = (Join-Path $env:LOCALAPPDATA 'YouTolmach\\UpdateCache')
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

function Get-Hash([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Assert-TrustedHttpsUrl([string]$Value) {
    $uri = $null
    if (-not [Uri]::TryCreate($Value,[UriKind]::Absolute,[ref]$uri)) { throw "Invalid download URL." }
    if ($uri.Scheme -ne 'https' -or -not [string]::IsNullOrEmpty($uri.UserInfo)) { throw "Only credential-free HTTPS URLs are allowed." }
    $allowed = @('github.com','raw.githubusercontent.com','objects.githubusercontent.com','release-assets.githubusercontent.com')
    if ($allowed -notcontains $uri.DnsSafeHost.ToLowerInvariant()) { throw "Download host is not allow-listed: $($uri.DnsSafeHost)" }
    return $uri
}
function Get-Download([string]$Url,[string]$Destination) {
    $uri = Assert-TrustedHttpsUrl $Url
    Invoke-WebRequest -UseBasicParsing -Uri $uri.AbsoluteUri -OutFile $Destination -TimeoutSec 900
    if (-not (Test-Path -LiteralPath $Destination -PathType Leaf)) { throw "Download did not create a file." }
}

$root = [IO.Path]::GetFullPath($InstallDirectory)
if (-not (Test-Path -LiteralPath $root -PathType Container) -or
    -not (Test-Path -LiteralPath (Join-Path $root 'YouTolmach.exe') -PathType Leaf)) {
    throw "InstallDirectory is not an existing YouTolmach installation."
}
if (Get-Process -Name 'YouTolmach' -ErrorAction SilentlyContinue) {
    throw "Close YouTolmach before updating."
}
$updater = Join-Path $PSScriptRoot 'UPDATE_PORTABLE.ps1'
if (-not (Test-Path -LiteralPath $updater -PathType Leaf)) { throw "UPDATE_PORTABLE.ps1 is missing beside this script." }

$manifestUri = Assert-TrustedHttpsUrl $ManifestUrl
[IO.Directory]::CreateDirectory($CacheDirectory) | Out-Null
$work = Join-Path ([IO.Path]::GetFullPath($CacheDirectory)) ([Guid]::NewGuid().ToString('N'))
[IO.Directory]::CreateDirectory($work) | Out-Null
$manifestPath = Join-Path $work 'manifest.update.json'
$packageDirectory = Join-Path $work 'packages'
[IO.Directory]::CreateDirectory($packageDirectory) | Out-Null

try {
    Write-Host 'Downloading update manifest...'
    Get-Download $manifestUri.AbsoluteUri $manifestPath
    if ((Get-Hash $manifestPath) -ne $ManifestSha256.ToLowerInvariant()) {
        throw 'Manifest SHA-256 mismatch. No package will be installed.'
    }
    $manifest = [IO.File]::ReadAllText($manifestPath,[Text.Encoding]::UTF8) | ConvertFrom-Json
    if ([int]$manifest.schemaVersion -ne 1 -or [string]$manifest.product -ne 'YouTolmach' -or
        [string]::IsNullOrWhiteSpace([string]$manifest.releaseVersion) -or @($manifest.packages).Count -eq 0) {
        throw 'Unsupported or incomplete update manifest.'
    }

    $seenNames = @{}
    foreach ($package in @($manifest.packages)) {
        $name = [string]$package.fileName
        if ([string]::IsNullOrWhiteSpace($name) -or $name -ne [IO.Path]::GetFileName($name) -or
            [IO.Path]::GetExtension($name).ToLowerInvariant() -ne '.zip' -or
            $seenNames.ContainsKey($name.ToLowerInvariant())) {
            throw 'Manifest contains an invalid or duplicate package filename.'
        }
        $seenNames[$name.ToLowerInvariant()] = $true
        if ([int64]$package.sizeBytes -le 0 -or [string]$package.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Invalid size or SHA-256 for package $name."
        }
        if ([string]::IsNullOrWhiteSpace([string]$package.downloadUrl)) {
            throw "Manifest has no downloadUrl for package $name."
        }
        $downloadUri = Assert-TrustedHttpsUrl ([string]$package.downloadUrl)
        $destination = Join-Path $packageDirectory $name
        Write-Host ("Downloading {0} ({1:N0} bytes)..." -f $name,[int64]$package.sizeBytes)
        Get-Download $downloadUri.AbsoluteUri $destination
        if ((Get-Item -LiteralPath $destination).Length -ne [int64]$package.sizeBytes) {
            throw "Package size mismatch: $name"
        }
        if ((Get-Hash $destination) -ne ([string]$package.sha256).ToLowerInvariant()) {
            throw "Package SHA-256 mismatch: $name"
        }
        Write-Host ("Verified: {0}" -f $name)
    }

    $summary = "Install YouTolmach $($manifest.releaseVersion); verified packages: $(@($manifest.packages).Count)."
    if (-not $PSCmdlet.ShouldProcess($root,$summary)) { return }
    & $updater -InstallDirectory $root -ManifestPath $manifestPath -ManifestSha256 $ManifestSha256 -PackageDirectory $packageDirectory -Confirm:$false
    if (-not $?) { throw 'Local updater did not complete successfully.' }
    Write-Host 'Online update completed. Download cache retained for diagnostics.'
    Write-Host ("Cache: {0}" -f $work)
} catch {
    Write-Warning ("Online update stopped. No unverified package was passed to the installer. Cache: {0}" -f $work)
    throw
}
