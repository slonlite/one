@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title YouTolmach Portable Installer
echo ============================================================
echo                 YouTolmach Portable
echo                    Network Installer
echo ============================================================
echo.
set "MANIFEST_URL=https://raw.githubusercontent.com/slonlite/one/REPLACE_WITH_COMMIT_SHA/2/YouTolmach_Developer_Kit/Bootstrapper/manifest.release.json"
set "MANIFEST_SHA256=REPLACE_WITH_64_CHARACTER_SHA256"
set "INSTALL_DIR=%~dp0YouTolmach_Portable"
if "%MANIFEST_URL%"=="https://raw.githubusercontent.com/slonlite/one/REPLACE_WITH_COMMIT_SHA/2/YouTolmach_Developer_Kit/Bootstrapper/manifest.release.json" goto NOT_CONFIGURED
if "%MANIFEST_SHA256%"=="REPLACE_WITH_64_CHARACTER_SHA256" goto NOT_CONFIGURED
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
:NOT_CONFIGURED
echo ERROR: This installer has not been connected to a published release yet.
echo The package ZIP files and pinned manifest must be published first.
echo Do not edit the SHA-256 manually or use an unverified manifest.
pause
exit /b 2
:FAILED
echo.
echo Installation failed. Read the error above.
echo Incomplete downloads are kept beside the install folder for resume.
pause
exit /b 1
