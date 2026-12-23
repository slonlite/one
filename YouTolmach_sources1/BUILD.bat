@echo off
setlocal
cd /d "%~dp0"
echo ==========================================
echo YouTolmach v0.02 - BUILD
echo ==========================================

where dotnet >nul 2>nul
if errorlevel 1 (
  echo ERROR: dotnet SDK not found.
  echo Install .NET 10 SDK and reopen this window.
  pause
  exit /b 1
)

dotnet --list-sdks
dotnet restore "YouTolmach\YouTolmach.csproj"
if errorlevel 1 goto failed

if exist "Publish" rmdir /s /q "Publish"
dotnet publish "YouTolmach\YouTolmach.csproj" -c Release -r win-x64 --self-contained true ^
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true ^
  -p:EnableCompressionInSingleFile=true -o "Publish"
if errorlevel 1 goto failed

rem Сначала берём инструменты из Tools рядом с BUILD.bat.
rem Если папки нет — проверяем прежний каталог bin\Release, указанный для v0.01.
set "TOOLS_SOURCE=Tools"
if not exist "%TOOLS_SOURCE%\yt-dlp.exe" (
  if exist "YouTolmach\bin\Release\net10.0-windows\win-x64\Tools\yt-dlp.exe" (
    set "TOOLS_SOURCE=YouTolmach\bin\Release\net10.0-windows\win-x64\Tools"
  )
)
if exist "%TOOLS_SOURCE%\yt-dlp.exe" (
  if not exist "Publish\Tools" mkdir "Publish\Tools"
  copy /y "%TOOLS_SOURCE%\yt-dlp.exe" "Publish\Tools\yt-dlp.exe" >nul
  if exist "%TOOLS_SOURCE%\ffmpeg.exe" copy /y "%TOOLS_SOURCE%\ffmpeg.exe" "Publish\Tools\ffmpeg.exe" >nul
  if exist "%TOOLS_SOURCE%\ffprobe.exe" copy /y "%TOOLS_SOURCE%\ffprobe.exe" "Publish\Tools\ffprobe.exe" >nul
  if exist "%TOOLS_SOURCE%\deno.exe" copy /y "%TOOLS_SOURCE%\deno.exe" "Publish\Tools\deno.exe" >nul
  echo Tools copied from "%TOOLS_SOURCE%" to Publish\Tools.
) else (
  echo WARNING: Tools not found. Copy yt-dlp.exe, ffmpeg.exe and deno.exe to Tools.
)

echo.
echo BUILD SUCCESS: Publish\YouTolmach.exe
echo Keep the Tools folder beside the application, as Publish\Tools.
pause
exit /b 0

:failed
echo.
echo BUILD FAILED. See errors above.
pause
exit /b 1
