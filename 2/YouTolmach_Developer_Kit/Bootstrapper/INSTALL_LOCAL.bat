@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title YouTolmach - Local Package Installer
echo ============================================================
echo            YouTolmach - Local Package Installer
echo ============================================================
echo.
set "ARTIFACTS=%~dp0BootstrapArtifacts"
set "INSTALL_DIR=%~dp0YouTolmach_Portable"
if not exist "%ARTIFACTS%\manifest.generated.json" (
  echo BootstrapArtifacts folder was not found beside this BAT.
  set /p "ARTIFACTS=Enter folder containing five ZIP files and manifest.generated.json: "
)
if not exist "%ARTIFACTS%\manifest.generated.json" (
  echo ERROR: manifest.generated.json was not found.
  pause
  exit /b 2
)
echo Package folder:
echo %ARTIFACTS%
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0INSTALL_FROM_LOCAL_PACKAGES.ps1" -ArtifactsDirectory "%ARTIFACTS%" -InstallDirectory "%INSTALL_DIR%"
if errorlevel 1 goto FAILED
echo.
echo Local installation completed.
echo Starting YouTolmach...
start "" "%INSTALL_DIR%\YouTolmach.exe"
exit /b 0
:FAILED
echo.
echo Installation failed. Read the error above.
pause
exit /b 1
