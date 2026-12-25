@echo off
setlocal
cd /d "%~dp0"
title YouTolmach Developer Kit packer
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0BUILD_DEVELOPER_KIT.ps1"
if errorlevel 1 (
  echo.
  echo Developer Kit packaging failed.
  pause
  exit /b 1
)
echo.
echo Developer Kit packaging completed.
pause
