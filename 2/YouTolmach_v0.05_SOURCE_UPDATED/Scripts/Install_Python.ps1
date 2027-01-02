param([Parameter(Mandatory=$true)][string]$AppRoot, [Parameter(Mandatory=$true)][ValidateSet('Translator','Silero')][string]$Component)
# Ставит изолированный Python в Tools\Python и пакеты выбранного компонента. Системный Python не используется.
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
[Console]::OutputEncoding = [Text.Encoding]::UTF8
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$runtime = Join-Path $AppRoot 'Tools\Python'
$python = Join-Path $runtime 'python.exe'

function Download([string]$Url, [string]$Path) {
    Write-Host "Загрузка: $Url"
    Invoke-WebRequest -Uri $Url -OutFile $Path -UseBasicParsing
}
function Run([string[]]$Arguments) {
    & $python @Arguments
    if ($LASTEXITCODE -ne 0) { throw "Python завершился с кодом $LASTEXITCODE" }
}

if (-not (Test-Path -LiteralPath (Join-Path $runtime 'runtime.ok'))) {
    if (Test-Path -LiteralPath $runtime) { Remove-Item -LiteralPath $runtime -Recurse -Force }
    New-Item -ItemType Directory -Force -Path $runtime | Out-Null
    $zip = Join-Path $runtime 'python.zip'
    Download 'https://www.python.org/ftp/python/3.12.10/python-3.12.10-embed-amd64.zip' $zip
    Expand-Archive -LiteralPath $zip -DestinationPath $runtime -Force
    Remove-Item -LiteralPath $zip
    $signature = Get-AuthenticodeSignature -LiteralPath $python
    if ($signature.Status -ne 'Valid' -or $signature.SignerCertificate.Subject -notmatch 'Python Software Foundation') {
        throw 'Подпись python.exe недействительна.'
    }
    Set-Content -LiteralPath (Join-Path $runtime 'python312._pth') -Encoding ASCII -Value @('python312.zip', '.', 'Lib\site-packages', 'import site')
    Set-Content -LiteralPath (Join-Path $runtime 'runtime.ok') -Value '3.12.10'
}

$pip = Join-Path $runtime 'pip-26.3.1-py3-none-any.whl'
Download 'https://files.pythonhosted.org/packages/81/58/267b69da183283de67d6f1567dca30b7725f556a5a96451a096e426097e4/pip-26.3.1-py3-none-any.whl' $pip
if ((Get-FileHash -LiteralPath $pip -Algorithm SHA256).Hash -ne '5a08f47025d7d2502ca1434017098ba9ad26ab253cbfde8065aa4accc0d22afb') { throw 'SHA-256 pip не совпадает.' }
$common = @("$pip\pip", 'install', '--no-cache-dir', '--no-warn-script-location', '--disable-pip-version-check', '--only-binary=:all:')

if ($Component -eq 'Translator') {
    Run ($common + @('ctranslate2==4.9.2', 'sentencepiece==0.2.3', 'numpy==2.5.5', 'pyyaml==6.0.3'))
    Run @('-c', 'import ctranslate2, sentencepiece')
    Set-Content -LiteralPath (Join-Path $runtime 'translator.ok') -Value 'ctranslate2 4.9.2'
    Remove-Item -LiteralPath $pip
    Write-Host 'Готово: движок прямого перевода установлен.'
    return
}

Run ($common + @('torch==2.16.0', 'numpy==2.5.5', 'silero-stress==1.5'))
Run ($common + @('--no-deps', 'num2words==0.5.14'))
Remove-Item -LiteralPath $pip

$final = Join-Path $AppRoot 'Tools\Silero'
$dir = "$final.installing"
if (Test-Path -LiteralPath $dir) { Remove-Item -LiteralPath $dir -Recurse -Force }
New-Item -ItemType Directory -Force -Path (Join-Path $dir 'models') | Out-Null
$models = @(
    @{ File = 'v5_6_ru.pt'; Accent = $false; Label = '5.6' },
    @{ File = 'v5_cis_base_nostress.pt'; Accent = $true; Label = 'CIS' }
)
$worker = Join-Path $AppRoot 'Scripts\silero_tts.py'
$voices = @()
foreach ($model in $models) {
    $path = Join-Path $dir ('models\' + $model.File)
    Download ('https://models.silero.ai/models/tts/ru/' + $model.File) $path
    # Silero не публикует контрольные суммы: хеш фиксируется при установке и проверяется перед каждым запуском.
    $hash = (Get-FileHash -LiteralPath $path -Algorithm SHA256).Hash.ToLowerInvariant()
    $json = & $python $worker list $path
    if ($LASTEXITCODE -ne 0) { throw "Не удалось прочитать голоса из $($model.File)" }
    foreach ($speaker in ($json | Select-Object -Last 1 | ConvertFrom-Json)) {
        if ($speaker -eq 'random') { continue }
        if ($model.Label -eq 'CIS' -and $speaker -notlike 'ru_*') { continue }
        $voices += [pscustomobject]@{ speaker = $speaker; label = $model.Label; model = $model.File; sha256 = $hash; accent = $model.Accent }
    }
}
if ($voices.Count -eq 0) { throw 'В моделях Silero не найдено русских голосов.' }
ConvertTo-Json -InputObject @($voices) | Set-Content -LiteralPath (Join-Path $dir 'voices.json') -Encoding UTF8

if (Test-Path -LiteralPath $final) { Remove-Item -LiteralPath $final -Recurse -Force }
Move-Item -LiteralPath $dir -Destination $final
Write-Host "Готово: установлено голосов Silero: $($voices.Count)"
