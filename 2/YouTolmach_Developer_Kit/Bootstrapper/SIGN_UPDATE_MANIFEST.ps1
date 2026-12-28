[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$ManifestPath,
    [string]$PrivateKeyPath = (Join-Path $env:USERPROFILE 'Documents\YouTolmachSigning\private-key.xml'),
    [string]$SignaturePath = ($ManifestPath + '.sig')
)
$ErrorActionPreference = 'Stop'
if (-not (Test-Path -LiteralPath $ManifestPath -PathType Leaf)) { throw "Manifest not found: $ManifestPath" }
if (-not (Test-Path -LiteralPath $PrivateKeyPath -PathType Leaf)) { throw "Private key not found: $PrivateKeyPath" }
$manifestBytes = [IO.File]::ReadAllBytes((Resolve-Path -LiteralPath $ManifestPath).Path)
$keyXml = [IO.File]::ReadAllText($PrivateKeyPath)
$rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
try {
    $rsa.FromXmlString($keyXml)
    if ($rsa.KeySize -lt 3072) { throw "Signing key must be RSA 3072-bit or stronger." }
    $oid = [Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
    $signature = $rsa.SignData($manifestBytes,$oid)
    $verified = $rsa.VerifyData($manifestBytes,$oid,$signature)
    if (-not $verified) { throw "Local signature verification failed." }
    $encoded = [Convert]::ToBase64String($signature)
    [IO.File]::WriteAllText([IO.Path]::GetFullPath($SignaturePath),$encoded,(New-Object Text.ASCIIEncoding))
    Write-Host "Manifest signature created and locally verified."
    Write-Host ("Signature: {0}" -f [IO.Path]::GetFullPath($SignaturePath))
    Write-Host ("Manifest SHA-256: {0}" -f (Get-FileHash -LiteralPath $ManifestPath -Algorithm SHA256).Hash.ToLowerInvariant())
} finally { $rsa.Dispose() }
