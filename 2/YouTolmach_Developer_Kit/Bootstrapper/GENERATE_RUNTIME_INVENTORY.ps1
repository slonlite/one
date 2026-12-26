param(
    [Parameter(Mandatory = $true)]
    [string]$PortableRoot,
    [string]$OutputPath = ".\runtime-inventory.local.json"
)
$ErrorActionPreference = "Stop"
$root = (Resolve-Path -LiteralPath $PortableRoot).Path
$files = Get-ChildItem -LiteralPath $root -File -Recurse |
    Where-Object { $_.FullName -notmatch '[\\/](Output|Temp|Logs|\.vs|obj|bin)[\\/]' } |
    Sort-Object { $_.FullName }
$items = @()
foreach ($file in $files) {
    $relative = $file.FullName.Substring($root.Length).TrimStart('\','/').Replace('\','/')
    $hash = (Get-FileHash -LiteralPath $file.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
    $sig = Get-AuthenticodeSignature -LiteralPath $file.FullName -ErrorAction SilentlyContinue
    $items += [ordered]@{
        path = $relative
        sizeBytes = [int64]$file.Length
        sha256 = $hash
        fileVersion = [string]$file.VersionInfo.FileVersion
        productVersion = [string]$file.VersionInfo.ProductVersion
        signatureStatus = [string]$sig.Status
        signer = if ($sig.SignerCertificate) { [string]$sig.SignerCertificate.Subject } else { "" }
    }
}
$result = [ordered]@{
    schemaVersion = 1
    generatedUtc = [DateTime]::UtcNow.ToString("o")
    sourceRoot = $root
    fileCount = $items.Count
    totalBytes = [int64](($items | Measure-Object -Property sizeBytes -Sum).Sum)
    files = $items
}
$out = [IO.Path]::GetFullPath($OutputPath)
[IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($out)) | Out-Null
[IO.File]::WriteAllText($out, ($result | ConvertTo-Json -Depth 8), (New-Object System.Text.UTF8Encoding($false)))
Write-Host "Inventory created: $out"
Write-Host ("Files: {0}; bytes: {1}" -f $items.Count, $result.totalBytes)
Write-Host "This is a local inventory, NOT proof of trusted origin or license compliance."
