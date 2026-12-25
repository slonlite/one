```bat
@echo off
chcp 65001 >nul
setlocal EnableExtensions

title YouTolmach v0.05 - Piper Ruslan Installer

set "ROOT=C:\_PROJECT\YouTolmach_v0.05"
set "TOOLS=%ROOT%\Publish\Tools"
set "VOICE=%ROOT%\Models\Piper"
set "TEMP_DIR=%TEMP%\YouTolmach_Piper_Install"

echo ========================================================
echo       YouTolmach v0.05 - Установка Piper Ruslan
echo ========================================================
echo.

if not exist "%ROOT%\YouTolmach.csproj" (
    echo [ОШИБКА] Не найден проект:
    echo %ROOT%
    pause
    exit /b 1
)

if not exist "%TOOLS%" mkdir "%TOOLS%"
if not exist "%VOICE%" mkdir "%VOICE%"
if not exist "%TEMP_DIR%" mkdir "%TEMP_DIR%"

echo [1/4] Проверка Piper...

if exist "%TOOLS%\piper.exe" (
    echo Piper уже установлен.
    goto MODEL
)

echo Загрузка Piper Windows x64...

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest 'https://github.com/rhasspy/piper/releases/download/2023.11.14-2/piper_windows_amd64.zip' -OutFile '%TEMP_DIR%\piper.zip'"

if errorlevel 1 goto ERROR

echo Распаковка Piper...

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "Expand-Archive -LiteralPath '%TEMP_DIR%\piper.zip' -DestinationPath '%TEMP_DIR%\piper_unpack' -Force"

if errorlevel 1 goto ERROR

for /r "%TEMP_DIR%\piper_unpack" %%F in (piper.exe) do (
    if not exist "%TOOLS%\piper.exe" (
        echo Найден %%F
        xcopy "%%~dpF*" "%TOOLS%\" /E /I /Y >nul
    )
)

if not exist "%TOOLS%\piper.exe" (
    echo [ОШИБКА] piper.exe не найден в архиве.
    goto ERROR
)

:MODEL
echo.
echo [2/4] Загрузка модели Ruslan medium...

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest 'https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/ruslan/medium/ru_RU-ruslan-medium.onnx' -OutFile '%VOICE%\ru_RU-ruslan-medium.onnx'"

if errorlevel 1 goto ERROR

echo.
echo [3/4] Загрузка конфигурации голоса...

powershell -NoProfile -ExecutionPolicy Bypass -Command ^
 "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest 'https://huggingface.co/rhasspy/piper-voices/resolve/main/ru/ru_RU/ruslan/medium/ru_RU-ruslan-medium.onnx.json' -OutFile '%VOICE%\ru_RU-ruslan-medium.onnx.json'"

if errorlevel 1 goto ERROR

echo.
echo [4/4] Проверка файлов...

if not exist "%TOOLS%\piper.exe" goto ERROR
if not exist "%VOICE%\ru_RU-ruslan-medium.onnx" goto ERROR
if not exist "%VOICE%\ru_RU-ruslan-medium.onnx.json" goto ERROR

echo.
echo Проверка запуска Piper...
"%TOOLS%\piper.exe" --help

if errorlevel 1 goto ERROR

echo.
echo ========================================================
echo          УСТАНОВКА PIPER ЗАВЕРШЕНА
echo ========================================================
echo.
echo Движок:
echo %TOOLS%\piper.exe
echo.
echo Голос:
echo %VOICE%\ru_RU-ruslan-medium.onnx
echo.
echo Конфигурация:
echo %VOICE%\ru_RU-ruslan-medium.onnx.json
echo.
echo Следующий этап - тест синтеза русской речи.
echo.
pause
exit /b 0

:ERROR
echo.
echo [ОШИБКА] Установка не завершена.
echo Проверьте подключение к интернету и наличие файлов.
echo.
pause
exit /b 1
```