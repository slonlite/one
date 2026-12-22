@echo off
cd /d "%~dp0"
if exist "Publish\YouTolmach.exe" (
  start "" "Publish\YouTolmach.exe"
) else (
  echo Application not built. Run BUILD.bat first.
  pause
)
