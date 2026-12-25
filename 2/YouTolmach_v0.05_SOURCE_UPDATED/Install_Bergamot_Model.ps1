
$ErrorActionPreference = "Stop"
$ProgressPreference = "SilentlyContinue"

$root = "C:\_PROJECT\YouTolmach_v0.05"
$dir = Join-Path $root "Models\Bergamot\en-ru"
$registryUrl = "https://storage.googleapis.com/moz-fx-translations-data--303e-prod-translations-data/db/models.json"

try {
    Write-Host "Bergamot EN-RU model installation"
    Write-Host "Reading official Mozilla registry..."

    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    $registry = Invoke-RestMethod -Uri $registryUrl -UseBasicParsing
    $entry = @($registry.models.'en-ru' | Where-Object {
        $_.releaseStatus -eq "Release Desktop"
    }) | Select-Object -First 1

    if ($null -eq $entry) {
        throw "Release Desktop EN-RU model not found."
    }

    New-Item -ItemType Directory -Force -Path $dir | Out-Null

    $items = @(
        @{ Key = "model"; Info = $entry.files.model },
        @{ Key = "vocab"; Info = $entry.files.vocab },
        @{ Key = "shortlist"; Info = $entry.files.lexicalShortlist }
    )

    foreach ($item in $items) {
        $url = "$($registry.baseUrl)/$($item.Info.path)"
        $gzName = [IO.Path]::GetFileName($item.Info.path)
        $outName = $gzName.Substring(0, $gzName.Length - 3)

        $gz = Join-Path $dir $gzName
        $out = Join-Path $dir $outName

        Write-Host "Downloading $gzName"
        Invoke-WebRequest -Uri $url -OutFile $gz -UseBasicParsing

        Write-Host "Extracting $outName"

        $inputStream = [IO.File]::OpenRead($gz)
        try {
            $gzipStream = [IO.Compression.GZipStream]::new(
                $inputStream,
                [IO.Compression.CompressionMode]::Decompress
            )
            try {
                $outputStream = [IO.File]::Create($out)
                try {
                    $gzipStream.CopyTo($outputStream)
                }
                finally {
                    $outputStream.Dispose()
                }
            }
            finally {
                $gzipStream.Dispose()
            }
        }
        finally {
            $inputStream.Dispose()
        }

        if (!(Test-Path $out) -or (Get-Item $out).Length -eq 0) {
            throw "Extracted file is missing or empty: $outName"
        }

        Remove-Item $gz
    }

    $model = Join-Path $dir "model.enru.intgemm.alphas.bin"
    $actualHash = (Get-FileHash $model -Algorithm SHA256).Hash.ToLowerInvariant()
    $expectedHash = $entry.files.model.uncompressedHash.ToLowerInvariant()

    Write-Host "Checking model SHA256..."

    if ($actualHash -ne $expectedHash) {
        throw "Model SHA256 mismatch!"
    }

    $config = @"
relative-paths: true
models:
- model.enru.intgemm.alphas.bin
vocabs:
- vocab.enru.spm
shortlist:
- lex.50.50.enru.s2t.bin
- false
beam-size: 1
normalize: 1.0
word-penalty: 0
max-length-break: 128
mini-batch-words: 1024
workspace: 128
max-length-factor: 2.0
skip-cost: true
cpu-threads: 0
quiet: true
quiet-translation: true
gemm-precision: int8shiftAlphaAll
"@

    $encoding = New-Object System.Text.UTF8Encoding($false)
    [IO.File]::WriteAllText(
        (Join-Path $dir "config.yml"),
        $config,
        $encoding
    )

    Write-Host ""
    Write-Host "SUCCESS: Bergamot EN-RU model installed."
    Get-ChildItem $dir | Format-Table Name, Length
    exit 0
}
catch {
    Write-Host ""
    Write-Host "INSTALLATION ERROR:"
    Write-Host $_.Exception.Message
    exit 1
}
