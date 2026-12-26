@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title YouTolmach - Build Bootstrap Packages

echo ============================================================
echo        YouTolmach - Bootstrap Package Builder
echo ============================================================
echo.
set "PORTABLE_ROOT=%~1"
if not defined PORTABLE_ROOT (
  set /p "PORTABLE_ROOT=Path to extracted YouTolmach_Portable_Compact folder: "
)
if not exist "%PORTABLE_ROOT%\YouTolmach.exe" (
  echo ERROR: YouTolmach.exe was not found in the selected folder.
  echo Select the extracted Portable root folder, not the ZIP file.
  pause
  exit /b 1
)
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0BUILD_BOOTSTRAP_PACKAGES.ps1" -PortableRoot "%PORTABLE_ROOT%" -OutputDirectory "%~dp0BootstrapArtifacts"
if errorlevel 1 (
  echo.
  echo PACKAGE BUILD FAILED.
  pause
  exit /b 1
)
echo.
echo Package generation finished. Review BootstrapArtifacts before publishing.
pause
exit /b 0
