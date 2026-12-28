[CmdletBinding(SupportsShouldProcess=$true, ConfirmImpact="High")]
param(
    [Parameter(Mandatory=$true)][string]$InstallDirectory,
    [Parameter(Mandatory=$true)][string]$ManifestPath,
    [Parameter(Mandatory=$true)][ValidatePattern('^[A-Fa-f0-9]{64}$')][string]$ManifestSha256,
    [Parameter(Mandatory=$true)][string]$ManifestSignaturePath,
    [Parameter(Mandatory=$true)][string]$PackageDirectory
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-Hash([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Get-SafeRelativePath([string]$Relative) {
    if ([string]::IsNullOrWhiteSpace($Relative) -or $Relative -match '^[\\/]' -or
        $Relative -match '^[A-Za-z]:' -or $Relative.Contains(':') -or
        $Relative -match '(^|[\\/])\.\.([\\/]|$)' -or $Relative -match '[\x00-\x1f]') {
        throw "Недопустимый относительный путь в манифесте/архиве: $Relative"
    }
    $normalized = $Relative.Replace('\','/')
    $parts = $normalized.Split('/')
    if ($parts -contains '' -or $parts -contains '.') { throw "Недопустимый путь: $Relative" }
    $protected = @('Output','Logs','Temp','Settings','UserData','Cookies')
    if ($protected -contains $parts[0]) { throw "Пакет обновления пытается затронуть защищённый каталог: $Relative" }
    return $normalized
}
function Get-TargetPath([string]$Root, [string]$Relative) {
    $safe = Get-SafeRelativePath $Relative
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $full = [IO.Path]::GetFullPath((Join-Path $Root ($safe.Replace('/','\'))))
    if (-not $full.StartsWith($rootFull,[StringComparison]::OrdinalIgnoreCase)) {
        throw "Путь выходит за пределы папки приложения: $Relative"
    }
    return $full
}
function Save-Journal($Journal, [string]$JournalPath) {
    $Journal | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $JournalPath -Encoding UTF8 -Confirm:$false
}
function Restore-Transaction([string]$Root, [string]$TransactionRoot, $Records, [string]$JournalPath, $Journal) {
    # Внутренние операции восстановления не должны запрашивать подтверждение по отдельности.
    $ConfirmPreference = 'None'
    if ($null -eq $Journal.PSObject.Properties['rolledBackUtc']) {
        $Journal | Add-Member -NotePropertyName rolledBackUtc -NotePropertyValue $null
    }
    if ($null -eq $Journal.PSObject.Properties['recoveryErrors']) {
        $Journal | Add-Member -NotePropertyName recoveryErrors -NotePropertyValue @()
    }
    Write-Host "Восстанавливаю предыдущие файлы..."
    $errors = New-Object System.Collections.Generic.List[string]
    for ($i = $Records.Count - 1; $i -ge 0; $i--) {
        $record = $Records[$i]
        $target = Get-TargetPath $Root ([string]$record.path)
        try {
            if ([bool]$record.existed) {
                $backup = Join-Path $TransactionRoot ("backup\" + ([string]$record.path).Replace('/','\'))
                $originalHash = [string]$record.originalSha256
                if (Test-Path -LiteralPath $backup -PathType Leaf) {
                    if ([string]::IsNullOrWhiteSpace($originalHash) -or (Get-Hash $backup) -ne $originalHash) {
                        throw "Резервная копия отсутствует или не прошла SHA-256: $backup"
                    }
                    $restoreTemp = $target + '.ytm-restore'
                    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
                    Copy-Item -LiteralPath $backup -Destination $restoreTemp -Force
                    if (Test-Path -LiteralPath $target -PathType Leaf) {
                        $restoreBackup = $restoreTemp + '.replace-backup'
                        if (Test-Path -LiteralPath $restoreBackup) { Remove-Item -LiteralPath $restoreBackup -Force }
                        [IO.File]::Replace($restoreTemp,$target,$restoreBackup)
                        if (Test-Path -LiteralPath $restoreBackup) { Remove-Item -LiteralPath $restoreBackup -Force }
                    } else {
                        [IO.File]::Move($restoreTemp,$target)
                    }
                    if ((Get-Hash $target) -ne $originalHash) { throw "Контрольная сумма восстановленного файла не совпала: $($record.path)" }
                } elseif (-not (Test-Path -LiteralPath $target -PathType Leaf) -or (Get-Hash $target) -ne $originalHash) {
                    throw "Нет проверенной резервной копии для восстановления: $($record.path)"
                }
            } else {
                if (Test-Path -LiteralPath $target -PathType Leaf) {
                    $newHash = [string]$record.newSha256
                    if ([string]::IsNullOrWhiteSpace($newHash) -or (Get-Hash $target) -ne $newHash) {
                        throw "Новый файл изменён после прерванной транзакции; автоматическое удаление запрещено: $($record.path)"
                    }
                    Remove-Item -LiteralPath $target -Force
                }
            }
            $record.status = 'rolledBack'
            Save-Journal $Journal $JournalPath
        } catch {
            [void]$errors.Add(("{0}: {1}" -f $record.path,$_.Exception.Message))
        }
    }
    if ($errors.Count -gt 0) {
        $Journal.status = 'recovery-required'
        $Journal.recoveryErrors = [string[]]$errors.ToArray()
        Save-Journal $Journal $JournalPath
        throw ("Не удалось полностью восстановить транзакцию. Резервные данные сохранены. " + ($errors -join '; '))
    }
    $Journal.status = 'rolledBack'
    $Journal.rolledBackUtc = [DateTime]::UtcNow.ToString('o')
    Save-Journal $Journal $JournalPath
}
function Recover-PendingTransactions([string]$Root) {
    $updateRoot = Join-Path $Root '.YouTolmach_Update'
    if (-not (Test-Path -LiteralPath $updateRoot -PathType Container)) { return }
    $journals = @(Get-ChildItem -LiteralPath $updateRoot -Filter 'transaction.json' -File -Recurse)
    foreach ($item in $journals) {
        $journal = [IO.File]::ReadAllText($item.FullName,[Text.Encoding]::UTF8) | ConvertFrom-Json
        if ([string]$journal.status -eq 'applying' -or [string]$journal.status -eq 'recovery-required') {
            Write-Warning ("Найдена незавершённая транзакция {0}; выполняю восстановление." -f $item.DirectoryName)
            Restore-Transaction $Root $item.DirectoryName @($journal.files) $item.FullName $journal
            Write-Host ("Незавершённая транзакция восстановлена: {0}" -f $item.DirectoryName)
        }
    }
}
function Expand-CheckedPackage($Package, [string]$ZipPath, [string]$StageRoot) {
    $expected = @{}
    foreach ($file in @($Package.files)) {
        $relative = Get-SafeRelativePath ([string]$file.path)
        $key = $relative.ToLowerInvariant()
        if ($expected.ContainsKey($key)) { throw "Повтор файла в манифесте: $relative" }
        if ([int64]$file.sizeBytes -lt 0 -or [string]$file.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Неверные размер или SHA-256 для $relative"
        }
        $expected[$key] = $file
    }
    $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $seen = @{}
        foreach ($entry in $archive.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $relative = Get-SafeRelativePath $entry.FullName
            $key = $relative.ToLowerInvariant()
            if (-not $expected.ContainsKey($key)) { throw "Лишний файл в архиве $($Package.id): $relative" }
            if ($seen.ContainsKey($key)) { throw "Повтор файла в ZIP: $relative" }
            $seen[$key] = $true
            $destination = Get-TargetPath $StageRoot $relative
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
            $input = $entry.Open()
            $output = [IO.File]::Open($destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try { $input.CopyTo($output) } finally { $output.Dispose(); $input.Dispose() }
            $meta = $expected[$key]
            if ((Get-Item -LiteralPath $destination).Length -ne [int64]$meta.sizeBytes) {
                throw "Размер распакованного файла не совпадает: $relative"
            }
            if ((Get-Hash $destination) -ne ([string]$meta.sha256).ToLowerInvariant()) {
                throw "SHA-256 распакованного файла не совпадает: $relative"
            }
        }
        foreach ($key in $expected.Keys) {
            if (-not $seen.ContainsKey($key)) { throw "В архиве отсутствует файл: $($expected[$key].path)" }
        }
    } finally { $archive.Dispose() }
}

$root = [IO.Path]::GetFullPath($InstallDirectory)
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw "Папка установки не найдена: $root" }
if (-not (Test-Path -LiteralPath (Join-Path $root 'YouTolmach.exe') -PathType Leaf)) {
    throw "В выбранной папке не найден YouTolmach.exe. Это не папка установленного приложения."
}
if (Get-Process -Name 'YouTolmach' -ErrorAction SilentlyContinue) {
    throw "Сначала полностью закройте YouTolmach. Обновление не должно выполняться во время перевода."
}
# Сначала автоматически завершаем откат транзакций, прерванных аварийным завершением/перезагрузкой.
Recover-PendingTransactions $root
$manifestFull = (Resolve-Path -LiteralPath $ManifestPath).Path
if ((Get-Hash $manifestFull) -ne $ManifestSha256.ToLowerInvariant()) {
    throw "SHA-256 манифеста не совпал. Обновление отменено."
}
if (-not (Test-Path -LiteralPath $ManifestSignaturePath -PathType Leaf)) { throw "Не найден файл цифровой подписи манифеста." }
$signatureText = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $ManifestSignaturePath).Path).Trim()
try { $signatureBytes = [Convert]::FromBase64String($signatureText) } catch { throw "Подпись манифеста имеет неверный формат Base64." }
$rsa = New-Object System.Security.Cryptography.RSACryptoServiceProvider
try {
    $rsa.FromXmlString('<RSAKeyValue><Modulus>oat2lvRQlL3LGuCKu6J7tCekz3D9PX6U9gsNweKUDTYgW0vHo70o+mBEZ7X59R/tCLsJEi4ReqeBCQSPNX9dl+hdQFuRBYsmMm7+j8wY5OkfZqzYpzPPlGOnMv7mSx8bcPT9Z9oa5WuVcbDokWVAkIOADbhpQ+MQZHyqHagx33MMX7kzX/VYQ9pZs6JpmJuz3HMs1Y6ZJhSIGwKltYLNByCej+FoYaIxHUl625v93Jxa+ugGjcYBF4Z3Wk1PnZF4VqB0a9ML27P6W+TZ5d90tfcqVMQGhoNIYHLTg0j+dtRmxA85Q1DnPWRn0xe0jNiAMwiNTnt1VyBbhryFfnRjsEdqCZt4Q0A00T+IF6RldXQdwbYCF1pp7U7/2kX2pw2CswTG3ESrOgJL1IqYuztJlTzCM4Zza4pMzMyZ+pkHY09mgDzth4JCA4VFI7V+zDCfO0BoYiJ7r+QXoPrUnVsJS4Nr5RNp81GicdnebXa67MpZiRBZac+C2zWcjCMKSZzp</Modulus><Exponent>AQAB</Exponent></RSAKeyValue>')
    $oid = [Security.Cryptography.CryptoConfig]::MapNameToOID('SHA256')
    if (-not $rsa.VerifyData([IO.File]::ReadAllBytes($manifestFull),$oid,$signatureBytes)) { throw "Цифровая подпись манифеста недействительна. Обновление отменено." }
} finally { $rsa.Dispose() }
Write-Host "Цифровая подпись манифеста проверена."
$manifest = [IO.File]::ReadAllText($manifestFull,[Text.Encoding]::UTF8) | ConvertFrom-Json
if ([int]$manifest.schemaVersion -ne 1 -or $manifest.product -ne 'YouTolmach') {
    throw "Неизвестный формат или продукт в манифесте."
}
if ([string]::IsNullOrWhiteSpace([string]$manifest.releaseVersion) -or @($manifest.packages).Count -eq 0) {
    throw "Манифест не содержит версии релиза или пакетов."
}

$packageRoot = [IO.Path]::GetFullPath($PackageDirectory)
if (-not (Test-Path -LiteralPath $packageRoot -PathType Container)) { throw "Не найдена папка с ZIP-пакетами: $packageRoot" }
$transactionId = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '-' + [Guid]::NewGuid().ToString('N')
$transactionRoot = Join-Path $root ('.YouTolmach_Update\' + $transactionId)
$stageRoot = Join-Path $transactionRoot 'staging'
$backupRoot = Join-Path $transactionRoot 'backup'
[IO.Directory]::CreateDirectory($stageRoot) | Out-Null
[IO.Directory]::CreateDirectory($backupRoot) | Out-Null

$records = New-Object System.Collections.Generic.List[object]
$seenAll = @{}
$applied = $false
try {
    foreach ($package in @($manifest.packages)) {
        if ([string]::IsNullOrWhiteSpace([string]$package.id) -or
            [string]$package.fileName -ne [IO.Path]::GetFileName([string]$package.fileName) -or
            [int64]$package.sizeBytes -le 0 -or [string]$package.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Некорректное описание пакета в манифесте."
        }
        $zip = Join-Path $packageRoot ([string]$package.fileName)
        if (-not (Test-Path -LiteralPath $zip -PathType Leaf)) { throw "Не найден ZIP-пакет: $($package.fileName)" }
        if ((Get-Item -LiteralPath $zip).Length -ne [int64]$package.sizeBytes) { throw "Размер ZIP не совпадает: $($package.fileName)" }
        if ((Get-Hash $zip) -ne ([string]$package.sha256).ToLowerInvariant()) { throw "SHA-256 ZIP не совпадает: $($package.fileName)" }
        Write-Host "Проверен архив: $($package.fileName)"
        foreach ($file in @($package.files)) {
            $key = (Get-SafeRelativePath ([string]$file.path)).ToLowerInvariant()
            if ($seenAll.ContainsKey($key)) { throw "Конфликт файлов между пакетами: $($file.path)" }
            $seenAll[$key] = $true
        }
        Expand-CheckedPackage $package $zip $stageRoot
    }

    # Стабильный порядок применения делает транзакцию предсказуемой и упрощает диагностику.
    $files = @(Get-ChildItem -LiteralPath $stageRoot -File -Recurse | Sort-Object FullName)
    foreach ($newFile in $files) {
        $relative = $newFile.FullName.Substring($stageRoot.TrimEnd('\').Length + 1).Replace('\','/')
        $target = Get-TargetPath $root $relative
        $existed = Test-Path -LiteralPath $target -PathType Leaf
        $records.Add([pscustomobject]@{ path=$relative; existed=$existed })
    }
    $summary = "Релиз $($manifest.releaseVersion): будет заменено/добавлено файлов: $($records.Count)."
    if (-not $PSCmdlet.ShouldProcess($root,$summary)) { return }
    # -Confirm должен спрашивать только один раз через ShouldProcess, а не для каждой внутренней операции.
    $ConfirmPreference = 'None'

    $journalFiles = New-Object System.Collections.ArrayList
    foreach ($journalRecord in $records) {
        [void]$journalFiles.Add([pscustomobject]@{
            path=[string]$journalRecord.path
            existed=[bool]$journalRecord.existed
            originalSha256=$(if ($journalRecord.existed) { Get-Hash (Get-TargetPath $root $journalRecord.path) } else { $null })
            newSha256=(Get-Hash (Get-TargetPath $stageRoot $journalRecord.path))
            status='pending'
        })
    }
    $journalProperties = @{
        product='YouTolmach'
        releaseVersion=[string]$manifest.releaseVersion
        startedUtc=[DateTime]::UtcNow.ToString('o')
        status='applying'
        completedUtc=$null
        files=[object[]]$journalFiles.ToArray()
    }
    $journal = New-Object PSObject -Property $journalProperties
    $journalPath = Join-Path $transactionRoot 'transaction.json'
    Save-Journal $journal $journalPath

    foreach ($record in $records) {
        $target = Get-TargetPath $root $record.path
        $staged = Get-TargetPath $stageRoot $record.path
        if ($record.existed) {
            $backup = Join-Path $backupRoot ($record.path.Replace('/','\'))
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup)) | Out-Null
            Copy-Item -LiteralPath $target -Destination $backup
            $expectedOldHash = [string](($journal.files | Where-Object { $_.path -eq $record.path } | Select-Object -First 1).originalSha256)
            if ((Get-Hash $backup) -ne $expectedOldHash) { throw "Проверка резервной копии не пройдена: $($record.path)" }
        }
        $journalRecord = $journal.files | Where-Object { $_.path -eq $record.path } | Select-Object -First 1
        $journalRecord.status = 'applying'
        Save-Journal $journal $journalPath
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        $temporary = $target + '.ytm-new'
        Copy-Item -LiteralPath $staged -Destination $temporary -Force
        if (Test-Path -LiteralPath $target -PathType Leaf) {
            # File.Replace in .NET Framework requires a valid backup path; null is not accepted.
            $replaceBackup = $temporary + '.replace-backup'
            if (Test-Path -LiteralPath $replaceBackup) {
                Remove-Item -LiteralPath $replaceBackup -Force
            }
            [IO.File]::Replace($temporary,$target,$replaceBackup)
            if (Test-Path -LiteralPath $replaceBackup) {
                Remove-Item -LiteralPath $replaceBackup -Force
            }
        } else {
            [IO.File]::Move($temporary,$target)
        }
        $journalRecord.status = 'applied'
        Save-Journal $journal $journalPath
    }

    foreach ($record in $records) {
        $target = Get-TargetPath $root $record.path
        $staged = Get-TargetPath $stageRoot $record.path
        if ((Get-Item -LiteralPath $target).Length -ne (Get-Item -LiteralPath $staged).Length -or
            (Get-Hash $target) -ne (Get-Hash $staged)) {
            throw "Проверка установленного файла не пройдена: $($record.path)"
        }
    }
    $journal.status = 'completed'
    $journal.completedUtc = [DateTime]::UtcNow.ToString('o')
    Save-Journal $journal $journalPath
    $applied = $true
    Write-Host ""
    Write-Host "Обновление файлов завершено: YouTolmach $($manifest.releaseVersion)"
    Write-Host "Резервная копия сохранена: $transactionRoot"
    Write-Host "Пользовательские каталоги Output, Logs, Temp и настройки не изменялись."
} catch {
    if ($records.Count -gt 0 -and $null -ne $journal) {
        try { Restore-Transaction $root $transactionRoot @($journal.files) $journalPath $journal } catch {
            Write-Error ("КРИТИЧЕСКИ: автоматический откат завершился ошибкой. Резервная копия сохранена в {0}. Ошибка: {1}" -f $transactionRoot,$_.Exception.Message)
        }
    }
    throw
} finally {
    if (-not $applied) {
        Write-Warning "Обновление не завершено. Временная папка и резервные копии сохранены для диагностики: $transactionRoot"
    }
}
)][string]$ManifestSha256,
    [Parameter(Mandatory=$true)][string]$ManifestSignaturePath,
    [Parameter(Mandatory=$true)][string]$PackageDirectory
)

$ErrorActionPreference = "Stop"
Add-Type -AssemblyName System.IO.Compression
Add-Type -AssemblyName System.IO.Compression.FileSystem

function Get-Hash([string]$Path) {
    return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
}
function Get-SafeRelativePath([string]$Relative) {
    if ([string]::IsNullOrWhiteSpace($Relative) -or $Relative -match '^[\\/]' -or
        $Relative -match '^[A-Za-z]:' -or $Relative.Contains(':') -or
        $Relative -match '(^|[\\/])\.\.([\\/]|$)' -or $Relative -match '[\x00-\x1f]') {
        throw "Недопустимый относительный путь в манифесте/архиве: $Relative"
    }
    $normalized = $Relative.Replace('\','/')
    $parts = $normalized.Split('/')
    if ($parts -contains '' -or $parts -contains '.') { throw "Недопустимый путь: $Relative" }
    $protected = @('Output','Logs','Temp','Settings','UserData','Cookies')
    if ($protected -contains $parts[0]) { throw "Пакет обновления пытается затронуть защищённый каталог: $Relative" }
    return $normalized
}
function Get-TargetPath([string]$Root, [string]$Relative) {
    $safe = Get-SafeRelativePath $Relative
    $rootFull = [IO.Path]::GetFullPath($Root).TrimEnd('\') + '\'
    $full = [IO.Path]::GetFullPath((Join-Path $Root ($safe.Replace('/','\'))))
    if (-not $full.StartsWith($rootFull,[StringComparison]::OrdinalIgnoreCase)) {
        throw "Путь выходит за пределы папки приложения: $Relative"
    }
    return $full
}
function Save-Journal($Journal, [string]$JournalPath) {
    $Journal | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath $JournalPath -Encoding UTF8 -Confirm:$false
}
function Restore-Transaction([string]$Root, [string]$TransactionRoot, $Records, [string]$JournalPath, $Journal) {
    # Внутренние операции восстановления не должны запрашивать подтверждение по отдельности.
    $ConfirmPreference = 'None'
    if ($null -eq $Journal.PSObject.Properties['rolledBackUtc']) {
        $Journal | Add-Member -NotePropertyName rolledBackUtc -NotePropertyValue $null
    }
    if ($null -eq $Journal.PSObject.Properties['recoveryErrors']) {
        $Journal | Add-Member -NotePropertyName recoveryErrors -NotePropertyValue @()
    }
    Write-Host "Восстанавливаю предыдущие файлы..."
    $errors = New-Object System.Collections.Generic.List[string]
    for ($i = $Records.Count - 1; $i -ge 0; $i--) {
        $record = $Records[$i]
        $target = Get-TargetPath $Root ([string]$record.path)
        try {
            if ([bool]$record.existed) {
                $backup = Join-Path $TransactionRoot ("backup\" + ([string]$record.path).Replace('/','\'))
                $originalHash = [string]$record.originalSha256
                if (Test-Path -LiteralPath $backup -PathType Leaf) {
                    if ([string]::IsNullOrWhiteSpace($originalHash) -or (Get-Hash $backup) -ne $originalHash) {
                        throw "Резервная копия отсутствует или не прошла SHA-256: $backup"
                    }
                    $restoreTemp = $target + '.ytm-restore'
                    [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
                    Copy-Item -LiteralPath $backup -Destination $restoreTemp -Force
                    if (Test-Path -LiteralPath $target -PathType Leaf) {
                        $restoreBackup = $restoreTemp + '.replace-backup'
                        if (Test-Path -LiteralPath $restoreBackup) { Remove-Item -LiteralPath $restoreBackup -Force }
                        [IO.File]::Replace($restoreTemp,$target,$restoreBackup)
                        if (Test-Path -LiteralPath $restoreBackup) { Remove-Item -LiteralPath $restoreBackup -Force }
                    } else {
                        [IO.File]::Move($restoreTemp,$target)
                    }
                    if ((Get-Hash $target) -ne $originalHash) { throw "Контрольная сумма восстановленного файла не совпала: $($record.path)" }
                } elseif (-not (Test-Path -LiteralPath $target -PathType Leaf) -or (Get-Hash $target) -ne $originalHash) {
                    throw "Нет проверенной резервной копии для восстановления: $($record.path)"
                }
            } else {
                if (Test-Path -LiteralPath $target -PathType Leaf) {
                    $newHash = [string]$record.newSha256
                    if ([string]::IsNullOrWhiteSpace($newHash) -or (Get-Hash $target) -ne $newHash) {
                        throw "Новый файл изменён после прерванной транзакции; автоматическое удаление запрещено: $($record.path)"
                    }
                    Remove-Item -LiteralPath $target -Force
                }
            }
            $record.status = 'rolledBack'
            Save-Journal $Journal $JournalPath
        } catch {
            [void]$errors.Add(("{0}: {1}" -f $record.path,$_.Exception.Message))
        }
    }
    if ($errors.Count -gt 0) {
        $Journal.status = 'recovery-required'
        $Journal.recoveryErrors = [string[]]$errors.ToArray()
        Save-Journal $Journal $JournalPath
        throw ("Не удалось полностью восстановить транзакцию. Резервные данные сохранены. " + ($errors -join '; '))
    }
    $Journal.status = 'rolledBack'
    $Journal.rolledBackUtc = [DateTime]::UtcNow.ToString('o')
    Save-Journal $Journal $JournalPath
}
function Recover-PendingTransactions([string]$Root) {
    $updateRoot = Join-Path $Root '.YouTolmach_Update'
    if (-not (Test-Path -LiteralPath $updateRoot -PathType Container)) { return }
    $journals = @(Get-ChildItem -LiteralPath $updateRoot -Filter 'transaction.json' -File -Recurse)
    foreach ($item in $journals) {
        $journal = [IO.File]::ReadAllText($item.FullName,[Text.Encoding]::UTF8) | ConvertFrom-Json
        if ([string]$journal.status -eq 'applying' -or [string]$journal.status -eq 'recovery-required') {
            Write-Warning ("Найдена незавершённая транзакция {0}; выполняю восстановление." -f $item.DirectoryName)
            Restore-Transaction $Root $item.DirectoryName @($journal.files) $item.FullName $journal
            Write-Host ("Незавершённая транзакция восстановлена: {0}" -f $item.DirectoryName)
        }
    }
}
function Expand-CheckedPackage($Package, [string]$ZipPath, [string]$StageRoot) {
    $expected = @{}
    foreach ($file in @($Package.files)) {
        $relative = Get-SafeRelativePath ([string]$file.path)
        $key = $relative.ToLowerInvariant()
        if ($expected.ContainsKey($key)) { throw "Повтор файла в манифесте: $relative" }
        if ([int64]$file.sizeBytes -lt 0 -or [string]$file.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Неверные размер или SHA-256 для $relative"
        }
        $expected[$key] = $file
    }
    $archive = [IO.Compression.ZipFile]::OpenRead($ZipPath)
    try {
        $seen = @{}
        foreach ($entry in $archive.Entries) {
            if ([string]::IsNullOrEmpty($entry.Name)) { continue }
            $relative = Get-SafeRelativePath $entry.FullName
            $key = $relative.ToLowerInvariant()
            if (-not $expected.ContainsKey($key)) { throw "Лишний файл в архиве $($Package.id): $relative" }
            if ($seen.ContainsKey($key)) { throw "Повтор файла в ZIP: $relative" }
            $seen[$key] = $true
            $destination = Get-TargetPath $StageRoot $relative
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($destination)) | Out-Null
            $input = $entry.Open()
            $output = [IO.File]::Open($destination,[IO.FileMode]::CreateNew,[IO.FileAccess]::Write,[IO.FileShare]::None)
            try { $input.CopyTo($output) } finally { $output.Dispose(); $input.Dispose() }
            $meta = $expected[$key]
            if ((Get-Item -LiteralPath $destination).Length -ne [int64]$meta.sizeBytes) {
                throw "Размер распакованного файла не совпадает: $relative"
            }
            if ((Get-Hash $destination) -ne ([string]$meta.sha256).ToLowerInvariant()) {
                throw "SHA-256 распакованного файла не совпадает: $relative"
            }
        }
        foreach ($key in $expected.Keys) {
            if (-not $seen.ContainsKey($key)) { throw "В архиве отсутствует файл: $($expected[$key].path)" }
        }
    } finally { $archive.Dispose() }
}

$root = [IO.Path]::GetFullPath($InstallDirectory)
if (-not (Test-Path -LiteralPath $root -PathType Container)) { throw "Папка установки не найдена: $root" }
if (-not (Test-Path -LiteralPath (Join-Path $root 'YouTolmach.exe') -PathType Leaf)) {
    throw "В выбранной папке не найден YouTolmach.exe. Это не папка установленного приложения."
}
if (Get-Process -Name 'YouTolmach' -ErrorAction SilentlyContinue) {
    throw "Сначала полностью закройте YouTolmach. Обновление не должно выполняться во время перевода."
}
# Сначала автоматически завершаем откат транзакций, прерванных аварийным завершением/перезагрузкой.
Recover-PendingTransactions $root
$manifestFull = (Resolve-Path -LiteralPath $ManifestPath).Path
if ((Get-Hash $manifestFull) -ne $ManifestSha256.ToLowerInvariant()) {
    throw "SHA-256 манифеста не совпал. Обновление отменено."
}
$manifest = [IO.File]::ReadAllText($manifestFull,[Text.Encoding]::UTF8) | ConvertFrom-Json
if ([int]$manifest.schemaVersion -ne 1 -or $manifest.product -ne 'YouTolmach') {
    throw "Неизвестный формат или продукт в манифесте."
}
if ([string]::IsNullOrWhiteSpace([string]$manifest.releaseVersion) -or @($manifest.packages).Count -eq 0) {
    throw "Манифест не содержит версии релиза или пакетов."
}

$packageRoot = [IO.Path]::GetFullPath($PackageDirectory)
if (-not (Test-Path -LiteralPath $packageRoot -PathType Container)) { throw "Не найдена папка с ZIP-пакетами: $packageRoot" }
$transactionId = [DateTime]::UtcNow.ToString('yyyyMMddTHHmmssZ') + '-' + [Guid]::NewGuid().ToString('N')
$transactionRoot = Join-Path $root ('.YouTolmach_Update\' + $transactionId)
$stageRoot = Join-Path $transactionRoot 'staging'
$backupRoot = Join-Path $transactionRoot 'backup'
[IO.Directory]::CreateDirectory($stageRoot) | Out-Null
[IO.Directory]::CreateDirectory($backupRoot) | Out-Null

$records = New-Object System.Collections.Generic.List[object]
$seenAll = @{}
$applied = $false
try {
    foreach ($package in @($manifest.packages)) {
        if ([string]::IsNullOrWhiteSpace([string]$package.id) -or
            [string]$package.fileName -ne [IO.Path]::GetFileName([string]$package.fileName) -or
            [int64]$package.sizeBytes -le 0 -or [string]$package.sha256 -notmatch '^[A-Fa-f0-9]{64}$') {
            throw "Некорректное описание пакета в манифесте."
        }
        $zip = Join-Path $packageRoot ([string]$package.fileName)
        if (-not (Test-Path -LiteralPath $zip -PathType Leaf)) { throw "Не найден ZIP-пакет: $($package.fileName)" }
        if ((Get-Item -LiteralPath $zip).Length -ne [int64]$package.sizeBytes) { throw "Размер ZIP не совпадает: $($package.fileName)" }
        if ((Get-Hash $zip) -ne ([string]$package.sha256).ToLowerInvariant()) { throw "SHA-256 ZIP не совпадает: $($package.fileName)" }
        Write-Host "Проверен архив: $($package.fileName)"
        foreach ($file in @($package.files)) {
            $key = (Get-SafeRelativePath ([string]$file.path)).ToLowerInvariant()
            if ($seenAll.ContainsKey($key)) { throw "Конфликт файлов между пакетами: $($file.path)" }
            $seenAll[$key] = $true
        }
        Expand-CheckedPackage $package $zip $stageRoot
    }

    # Стабильный порядок применения делает транзакцию предсказуемой и упрощает диагностику.
    $files = @(Get-ChildItem -LiteralPath $stageRoot -File -Recurse | Sort-Object FullName)
    foreach ($newFile in $files) {
        $relative = $newFile.FullName.Substring($stageRoot.TrimEnd('\').Length + 1).Replace('\','/')
        $target = Get-TargetPath $root $relative
        $existed = Test-Path -LiteralPath $target -PathType Leaf
        $records.Add([pscustomobject]@{ path=$relative; existed=$existed })
    }
    $summary = "Релиз $($manifest.releaseVersion): будет заменено/добавлено файлов: $($records.Count)."
    if (-not $PSCmdlet.ShouldProcess($root,$summary)) { return }
    # -Confirm должен спрашивать только один раз через ShouldProcess, а не для каждой внутренней операции.
    $ConfirmPreference = 'None'

    $journalFiles = New-Object System.Collections.ArrayList
    foreach ($journalRecord in $records) {
        [void]$journalFiles.Add([pscustomobject]@{
            path=[string]$journalRecord.path
            existed=[bool]$journalRecord.existed
            originalSha256=$(if ($journalRecord.existed) { Get-Hash (Get-TargetPath $root $journalRecord.path) } else { $null })
            newSha256=(Get-Hash (Get-TargetPath $stageRoot $journalRecord.path))
            status='pending'
        })
    }
    $journalProperties = @{
        product='YouTolmach'
        releaseVersion=[string]$manifest.releaseVersion
        startedUtc=[DateTime]::UtcNow.ToString('o')
        status='applying'
        completedUtc=$null
        files=[object[]]$journalFiles.ToArray()
    }
    $journal = New-Object PSObject -Property $journalProperties
    $journalPath = Join-Path $transactionRoot 'transaction.json'
    Save-Journal $journal $journalPath

    foreach ($record in $records) {
        $target = Get-TargetPath $root $record.path
        $staged = Get-TargetPath $stageRoot $record.path
        if ($record.existed) {
            $backup = Join-Path $backupRoot ($record.path.Replace('/','\'))
            [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($backup)) | Out-Null
            Copy-Item -LiteralPath $target -Destination $backup
            $expectedOldHash = [string](($journal.files | Where-Object { $_.path -eq $record.path } | Select-Object -First 1).originalSha256)
            if ((Get-Hash $backup) -ne $expectedOldHash) { throw "Проверка резервной копии не пройдена: $($record.path)" }
        }
        $journalRecord = $journal.files | Where-Object { $_.path -eq $record.path } | Select-Object -First 1
        $journalRecord.status = 'applying'
        Save-Journal $journal $journalPath
        [IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($target)) | Out-Null
        $temporary = $target + '.ytm-new'
        Copy-Item -LiteralPath $staged -Destination $temporary -Force
        if (Test-Path -LiteralPath $target -PathType Leaf) {
            # File.Replace in .NET Framework requires a valid backup path; null is not accepted.
            $replaceBackup = $temporary + '.replace-backup'
            if (Test-Path -LiteralPath $replaceBackup) {
                Remove-Item -LiteralPath $replaceBackup -Force
            }
            [IO.File]::Replace($temporary,$target,$replaceBackup)
            if (Test-Path -LiteralPath $replaceBackup) {
                Remove-Item -LiteralPath $replaceBackup -Force
            }
        } else {
            [IO.File]::Move($temporary,$target)
        }
        $journalRecord.status = 'applied'
        Save-Journal $journal $journalPath
    }

    foreach ($record in $records) {
        $target = Get-TargetPath $root $record.path
        $staged = Get-TargetPath $stageRoot $record.path
        if ((Get-Item -LiteralPath $target).Length -ne (Get-Item -LiteralPath $staged).Length -or
            (Get-Hash $target) -ne (Get-Hash $staged)) {
            throw "Проверка установленного файла не пройдена: $($record.path)"
        }
    }
    $journal.status = 'completed'
    $journal.completedUtc = [DateTime]::UtcNow.ToString('o')
    Save-Journal $journal $journalPath
    $applied = $true
    Write-Host ""
    Write-Host "Обновление файлов завершено: YouTolmach $($manifest.releaseVersion)"
    Write-Host "Резервная копия сохранена: $transactionRoot"
    Write-Host "Пользовательские каталоги Output, Logs, Temp и настройки не изменялись."
} catch {
    if ($records.Count -gt 0 -and $null -ne $journal) {
        try { Restore-Transaction $root $transactionRoot @($journal.files) $journalPath $journal } catch {
            Write-Error ("КРИТИЧЕСКИ: автоматический откат завершился ошибкой. Резервная копия сохранена в {0}. Ошибка: {1}" -f $transactionRoot,$_.Exception.Message)
        }
    }
    throw
} finally {
    if (-not $applied) {
        Write-Warning "Обновление не завершено. Временная папка и резервные копии сохранены для диагностики: $transactionRoot"
    }
}
