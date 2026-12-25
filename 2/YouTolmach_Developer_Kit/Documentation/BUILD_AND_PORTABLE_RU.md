# Сборка и упаковка Portable

## Разделение ролей

**Компьютер разработчика:** совместимый .NET SDK, исходники, подготовленные внешние зависимости, инструменты сборки.  
**Компьютер конечного пользователя:** только распакованный Portable-каталог; SDK, Visual Studio, CMake, Git, Python и отдельно установленный .NET Runtime не предполагаются.

## Требования проекта

В `YouTolmach.csproj` указан `net10.0-windows`, WPF и пакет `BergamotTranslatorSharp 0.7.0`. Публикация настроена для `win-x64`, `SelfContained=true`, single-file и включения нативных библиотек для self-extract.

На машине разработчика проверьте:

```powershell
dotnet --info
dotnet --list-sdks
dotnet --list-runtimes
```

Используйте SDK, который поддерживает целевой TFM проекта, и установите необходимые targeting packs. Не меняйте TargetFramework наугад: фиксируйте изменение в changelog и проверяйте NuGet restore/build.

## Подготовка runtime payload

Текущий `BUILD_PORTABLE.bat` ищет payload в таком порядке:

1. `Payload\` рядом со скриптом;
2. папка Tools/Models рядом со скриптом;
3. локальная сборка `C:\_PROJECT\YouTolmach_v0.05\bin\Release\net10.0-windows`.

В payload должны присутствовать как минимум:

- Tools: ffmpeg.exe, ffprobe.exe, yt-dlp.exe, deno.exe;
- whisper-cli.exe, whisper.dll, ggml.dll, ggml-base.dll, ggml-cpu.dll, ggml-vulkan.dll и все DLL конкретной сборки;
- Piper C++: piper_exe.exe, piper.dll, onnxruntime.dll, onnxruntime_providers_shared.dll, espeak-ng-data и прочие runtime-файлы конкретной сборки;
- Models/Whisper/ggml-base.bin;
- полная модель Bergamot в Models/Bergamot/en-ru;
- Models/Piper/ru_RU-ruslan-medium.onnx и JSON рядом.

Список выше — минимум текущего сборщика, а не исчерпывающий список DLL для любой будущей версии движка. Сверяйте его с реальным комплектом сборки и логами загрузки.

## Запуск сборки

Из каталога исходников:

```cmd
BUILD_PORTABLE.bat
```

Сценарий выполняет restore/publish, копирует Tools и Models, добавляет пользовательские документы и создаёт `YouTolmach_Portable.zip`. Он проверяет наличие выбранных файлов, но сам по себе не подтверждает их происхождение, лицензии, SHA-256 или работоспособность. Не считайте надпись BUILD COMPLETE доказательством чистого теста.

## После сборки

1. Проверьте содержимое ZIP и отсутствие личных файлов, cookies, тестовых видео и журналов.
2. Убедитесь, что Output и Temp пусты, а Logs не содержат пользовательских данных.
3. Сверьте версии и контрольные суммы внешних компонентов с доверенным manifest.
4. Рассчитайте SHA-256 итогового ZIP:
   `Get-FileHash .\YouTolmach_Portable.zip -Algorithm SHA256`
5. Распакуйте пакет в новую папку и запустите приложение от обычного пользователя.
6. Проведите полный тест на чистой Windows 10/11 x64 без SDK и .NET Runtime.
7. Только после прохождения тестов помечайте архив как релизный.

## Ограничения текущего сборщика

Существующий BAT не загружает весь runtime payload из единого официального каталога, не проверяет SHA-256 каждого бинарника и не формирует полный SBOM. Он использует заранее подготовленные файлы. Будущий manifest должен хранить для каждого компонента название, версию, официальный источник, размер, SHA-256, лицензию, зависимости и архитектуру. Если доверенная контрольная сумма неизвестна, компонент должен получить статус «не проверен», а не выдуманный hash.

## Developer Kit

Из папки `2` запустите `YouTolmach_Developer_Kit\BUILD_DEVELOPER_KIT.bat`. Скрипт упакует документацию и соседнюю папку исходников. Он не собирает Portable и не загружает внешние движки.
