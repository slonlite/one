@echo off
setlocal
cd /d "%~dp0"
title YouTolmach v0.05 - First start

echo ============================================================
echo                 YouTolmach v0.05
echo            Portable first-start check
echo ============================================================
echo.
if not exist "YouTolmach.exe" (
  echo ERROR: YouTolmach.exe is missing.
  echo Extract the complete YouTolmach_Portable archive first.
  pause
  exit /b 1
)
for %%D in (Tools Models Output Temp Logs) do if not exist "%%D" mkdir "%%D"

set "MISSING=0"
for %%F in ("Tools\ffmpeg.exe" "Tools\ffprobe.exe" "Tools\yt-dlp.exe" "Tools\whisper-cli.exe" "Tools\deno.exe" "Models\Whisper\ggml-base.bin" "Models\Bergamot\en-ru\config.yml" "Models\Piper\ru_RU-ruslan-medium.onnx" "Models\Piper\ru_RU-ruslan-medium.onnx.json") do (
  if not exist "%%~F" (
    echo Missing: %%~F
    set "MISSING=1"
  )
)
if not exist "Tools\PiperCpp\piper_exe.exe" if not exist "Tools\piper_exe.exe" (
  echo Missing: Piper C++ engine
  set "MISSING=1"
)

if "%MISSING%"=="1" (
  echo.
  echo Some required files are missing.
  echo This archive does not contain a complete runtime payload.
  echo Re-extract the full Portable package or restore the missing files.
  pause
  exit /b 2
)

echo All mandatory files were found.
echo No developer tools or separately installed .NET runtime are required.
echo Starting YouTolmach...
start "" "YouTolmach.exe"
exit /b 0
