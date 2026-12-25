@echo off
chcp 65001 >nul
setlocal EnableExtensions

set "APP=C:\_PROJECT\YouTolmach_v0.05\Publish"
set "TOOLS=%APP%\Tools"
set "ZIP=%TEMP%\whisper-vulkan-win-x64.zip"
set "EXTRACT=%TEMP%\YouTolmach_whisper_extract"
set "URL=https://github.com/DomoticX/whisper.cpp-windows-vulkan/releases/download/v1.0/whisper.cpp-windows-vulkan.zip"

echo ============================================================
echo YouTolmach v0.05 - установка Whisper.cpp (Vulkan + CPU)
echo ============================================================

if not exist "%APP%\YouTolmach.exe" (
  echo [ОШИБКА] Не найден %APP%\YouTolmach.exe
  echo Сначала выполните сборку YouTolmach v0.05.
  pause
  exit /b 1
)

if not exist "%TOOLS%" mkdir "%TOOLS%"
if exist "%EXTRACT%" rmdir /s /q "%EXTRACT%"
mkdir "%EXTRACT%" || goto :fail

echo.
echo [1/4] Скачивание Windows x64 сборки Whisper.cpp...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "$ProgressPreference='SilentlyContinue'; Invoke-WebRequest -UseBasicParsing '%URL%' -OutFile '%ZIP%'"
if errorlevel 1 goto :fail
if not exist "%ZIP%" goto :fail

echo.
echo [2/4] Распаковка...
powershell -NoProfile -ExecutionPolicy Bypass -Command ^
  "Expand-Archive -LiteralPath '%ZIP%' -DestinationPath '%EXTRACT%' -Force"
if errorlevel 1 goto :fail

echo.
echo [3/4] Установка whisper-cli.exe и DLL в Publish\Tools...
set "WHISPER_EXE="
for /r "%EXTRACT%" %%F in (whisper-cli.exe) do (
  if not defined WHISPER_EXE set "WHISPER_EXE=%%F"
)
if not defined WHISPER_EXE (
  echo [ОШИБКА] В архиве не найден whisper-cli.exe
  goto :fail
)

copy /y "%WHISPER_EXE%" "%TOOLS%\whisper-cli.exe" >nul
if errorlevel 1 goto :fail

for /r "%EXTRACT%" %%F in (*.dll) do (
  copy /y "%%F" "%TOOLS%\" >nul
)

echo.
echo [4/4] Проверка запуска...
"%TOOLS%\whisper-cli.exe" --help > "%TEMP%\yt_whisper_help.txt" 2>&1
if errorlevel 1 (
  echo [ПРЕДУПРЕЖДЕНИЕ] whisper-cli.exe найден, но проверка --help вернула ошибку.
  echo Возможно, не хватает системной библиотеки или Vulkan runtime.
  type "%TEMP%\yt_whisper_help.txt"
) else (
  echo [OK] whisper-cli.exe запускается.
)

echo.
echo Установлены файлы:
dir /b "%TOOLS%\whisper-cli.exe" "%TOOLS%\*.dll"
echo.
echo Папка: %TOOLS%
echo ВАЖНО: этот пакет содержит Vulkan backend и CPU backend.
echo Текущая версия приложения пока запускает CLI обычным способом;
echo автоматический повтор с принудительным CPU (-ng) требует обновления MainWindow.
echo.
del "%ZIP%" >nul 2>&1
rmdir /s /q "%EXTRACT%" >nul 2>&1
pause
exit /b 0

:fail
echo.
echo [ОШИБКА] Установка Whisper не завершена.
echo Временные файлы оставлены для диагностики:
echo ZIP: %ZIP%
echo Распаковка: %EXTRACT%
pause
exit /b 1
