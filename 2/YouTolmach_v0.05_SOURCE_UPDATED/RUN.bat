@echo off
setlocal
cd /d "%~dp0"
if exist "YouTolmach_Portable\YouTolmach.exe" (
  start "" "YouTolmach_Portable\YouTolmach.exe"
) else (
  echo Portable package not found.
  echo Run BUILD_PORTABLE.bat on the maintainer PC first.
  pause
)
