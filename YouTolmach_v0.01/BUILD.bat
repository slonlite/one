@echo off
setlocal
cd /d "%~dp0"
echo ==========================================
echo YouTolmach v0.01 - BUILD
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

dotnet publish "YouTolmach\YouTolmach.csproj" -c Release -r win-x64 --self-contained true ^
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true ^
  -p:EnableCompressionInSingleFile=true -o "Publish"
if errorlevel 1 goto failed

if exist "Tools\yt-dlp.exe" copy /y "Tools\yt-dlp.exe" "Publish\yt-dlp.exe" >nul
if exist "Tools\ffmpeg.exe" copy /y "Tools\ffmpeg.exe" "Publish\ffmpeg.exe" >nul

echo.
echo BUILD SUCCESS: Publish\YouTolmach.exe
pause
exit /b 0

:failed
echo.
echo BUILD FAILED. See errors above.
pause
exit /b 1
