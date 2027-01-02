@echo off
chcp 65001 >nul
setlocal EnableExtensions
cd /d "%~dp0"
title YouTolmach Portable Installer
echo ============================================================
echo                 YouTolmach Portable
echo                 Network Installer
echo ============================================================
echo.
set "MANIFEST_URL=https://raw.githubusercontent.com/slonlite/one/6ea82d12c219781e95525fcfe14afcf7da204923/2/YouTolmach_Developer_Kit/Bootstrapper/manifest.release.json"
set "MANIFEST_SHA256=22ad1dfcd0963000520a17f5cbae056cc504ff500ce22b3ba9a427a7331af058"
set "INSTALL_DIR=%~dp0YouTolmach_Portable"
if not exist "%~dp0INSTALL_PORTABLE.ps1" (
  echo ERROR: INSTALL_PORTABLE.ps1 is missing beside this installer.
  pause
  exit /b 2
)
echo Installing to:
echo %INSTALL_DIR%
echo.
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0INSTALL_PORTABLE.ps1" -ManifestUrl "%MANIFEST_URL%" -ManifestSha256 "%MANIFEST_SHA256%" -InstallDirectory "%INSTALL_DIR%"
if errorlevel 1 goto FAILED
echo.
echo Installation completed.
echo Starting YouTolmach...
start "" "%INSTALL_DIR%\YouTolmach.exe"
exit /b 0
:FAILED
echo.
echo Installation failed. Read the error above.
echo Incomplete downloads are kept beside the install folder for resume.
pause
exit /b 1
