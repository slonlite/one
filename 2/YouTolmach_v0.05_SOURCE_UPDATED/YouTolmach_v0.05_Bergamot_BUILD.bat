
@echo off
setlocal
title YouTolmach v0.05 - Bergamot

set "ROOT=C:\_PROJECT\YouTolmach_v0.05"

echo ==========================================
echo YouTolmach v0.05 - Bergamot preparation
echo ==========================================
echo.

if not exist "%ROOT%\YouTolmach.csproj" (
    echo ERROR: YouTolmach.csproj not found.
    echo Check project folder.
    pause
    exit /b 1
)

if not exist "%ROOT%\Publish\Tools\whisper-cli.exe" (
    echo ERROR: whisper-cli.exe not found.
    pause
    exit /b 1
)

if not exist "%ROOT%\Publish\Models\Whisper\ggml-base.bin" (
    echo ERROR: Whisper base model not found.
    pause
    exit /b 1
)

echo Existing Whisper installation found.
echo Existing Publish folder will NOT be deleted.
echo.
echo This BAT is only a safety check.
echo Bergamot integration is not applied yet.
echo.
pause
