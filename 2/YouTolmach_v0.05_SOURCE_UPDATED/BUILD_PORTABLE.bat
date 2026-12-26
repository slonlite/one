@echo off
setlocal EnableExtensions
cd /d "%~dp0"
title YouTolmach v0.05 - Portable builder

echo ============================================================
echo                 YouTolmach v0.05
echo          Self-contained Windows x64 Portable
echo ============================================================
echo.
echo This script is for the project maintainer only.
echo End users do NOT need .NET SDK, Visual Studio, CMake or Git.
echo.

where dotnet >nul 2>nul
if errorlevel 1 (
  echo ERROR: .NET SDK not found on the build computer.
  echo Install a compatible .NET SDK only on the maintainer PC.
  pause
  exit /b 1
)

set "PAYLOAD="
if exist "%~dp0Payload\Tools\ffmpeg.exe" set "PAYLOAD=%~dp0Payload"
if not defined PAYLOAD if exist "%~dp0Tools\ffmpeg.exe" set "PAYLOAD=%~dp0"
if not defined PAYLOAD if exist "C:\_PROJECT\YouTolmach_v0.05\bin\Release\net10.0-windows\Tools\ffmpeg.exe" set "PAYLOAD=C:\_PROJECT\YouTolmach_v0.05\bin\Release\net10.0-windows"

if not defined PAYLOAD (
  echo ERROR: runtime payload not found.
  echo Expected Payload\Tools and Payload\Models beside this script,
  echo or the existing local build at C:\_PROJECT\YouTolmach_v0.05\bin\Release\net10.0-windows.
  pause
  exit /b 1
)

echo Runtime payload: "%PAYLOAD%"
echo.
echo [1/4] Restore and publish self-contained app...
if exist "Portable.new" rmdir /s /q "Portable.new"
dotnet restore "YouTolmach.csproj"
if errorlevel 1 goto failed
dotnet publish "YouTolmach.csproj" -c Release -r win-x64 --self-contained true ^
  -p:PublishSingleFile=true -p:IncludeNativeLibrariesForSelfExtract=true ^
  -p:EnableCompressionInSingleFile=true -p:PublishTrimmed=false ^
  -o "Portable.new"
if errorlevel 1 goto failed

echo.
echo [2/4] Copy tools and models...
if not exist "%PAYLOAD%\Tools\ffmpeg.exe" goto missing
if not exist "%PAYLOAD%\Tools\ffprobe.exe" goto missing
if not exist "%PAYLOAD%\Tools\yt-dlp.exe" goto missing
if not exist "%PAYLOAD%\Tools\whisper-cli.exe" goto missing
if not exist "%PAYLOAD%\Tools\ggml.dll" goto missing
if not exist "%PAYLOAD%\Tools\ggml-base.dll" goto missing
if not exist "%PAYLOAD%\Tools\ggml-cpu.dll" goto missing
if not exist "%PAYLOAD%\Tools\deno.exe" goto missing
if not exist "%PAYLOAD%\Tools\PiperCpp\piper_exe.exe" if not exist "%PAYLOAD%\Tools\piper_exe.exe" goto missing
if not exist "%PAYLOAD%\Tools\PiperCpp\piper.dll" if not exist "%PAYLOAD%\Tools\piper.dll" goto missing
if not exist "%PAYLOAD%\Tools\PiperCpp\onnxruntime.dll" if not exist "%PAYLOAD%\Tools\onnxruntime.dll" goto missing
if not exist "%PAYLOAD%\Tools\PiperCpp\espeak-ng-data" if not exist "%PAYLOAD%\Tools\espeak-ng-data" goto missing
if not exist "%PAYLOAD%\Tools\whisper.dll" goto missing
if not exist "%PAYLOAD%\Tools\ggml-vulkan.dll" goto missing
if not exist "%PAYLOAD%\Models\Whisper\ggml-base.bin" goto missing
if not exist "%PAYLOAD%\Models\Bergamot\en-ru\config.yml" goto missing
if not exist "%PAYLOAD%\Models\Piper\ru_RU-ruslan-medium.onnx" goto missing
if not exist "%PAYLOAD%\Models\Piper\ru_RU-ruslan-medium.onnx.json" goto missing

xcopy "%PAYLOAD%\Tools" "Portable.new\Tools\" /E /I /H /Y >nul
if errorlevel 1 goto failed
xcopy "%PAYLOAD%\Models" "Portable.new\Models\" /E /I /H /Y >nul
if errorlevel 1 goto failed

rem Remove confirmed redundant files from the staging copy only.
rem The source payload remains untouched.
if exist "Portable.new\Models\ggml-base.bin" del /q "Portable.new\Models\ggml-base.bin"
if exist "Portable.new\YouTolmach.pdb" del /q "Portable.new\YouTolmach.pdb"
for %%F in (bench.exe main.exe test-vad.exe test-vad-full.exe whisper-bench.exe whisper-quantize.exe whisper-server.exe whisper-vad-speech-segments.exe) do (
  if exist "Portable.new\Tools\%%F" del /q "Portable.new\Tools\%%F"
)

echo.
echo [3/4] Add user setup and documentation...
copy /y "YouTolmach_Setup.bat" "Portable.new\YouTolmach_Setup.bat" >nul
copy /y "README_RU.md" "Portable.new\README_RU.md" >nul
copy /y "CHANGELOG.md" "Portable.new\CHANGELOG.md" >nul
if not exist "Documentation\ARCHITECTURE_RU.md" goto missingdocs
if not exist "Documentation\BUILD_AND_PORTABLE_RU.md" goto missingdocs
if not exist "Documentation\TEST_PLAN_RU.md" goto missingdocs
if not exist "Documentation\ROADMAP_RU.md" goto missingdocs
if not exist "LICENSES\THIRD-PARTY-NOTICES.md" goto missingdocs
xcopy "Documentation" "Portable.new\Documentation\" /E /I /H /Y >nul
if errorlevel 1 goto failed
xcopy "LICENSES" "Portable.new\LICENSES\" /E /I /H /Y >nul
if errorlevel 1 goto failed
if not exist "Portable.new\Output" mkdir "Portable.new\Output"
if not exist "Portable.new\Temp" mkdir "Portable.new\Temp"
if not exist "Portable.new\Logs" mkdir "Portable.new\Logs"

echo.
echo [4/4] Verify required files...
for %%F in ("Portable.new\YouTolmach.exe" "Portable.new\Tools\ffmpeg.exe" "Portable.new\Tools\ffprobe.exe" "Portable.new\Tools\yt-dlp.exe" "Portable.new\Tools\whisper-cli.exe" "Portable.new\Models\Whisper\ggml-base.bin" "Portable.new\Models\Bergamot\en-ru\config.yml" "Portable.new\Models\Piper\ru_RU-ruslan-medium.onnx") do (
  if not exist "%%~F" (
    echo ERROR: missing %%~F
    goto failed
  )
)

if exist "YouTolmach_Portable_Compact" rmdir /s /q "YouTolmach_Portable_Compact"
move "Portable.new" "YouTolmach_Portable_Compact" >nul
if errorlevel 1 goto failed

echo.
echo Creating compact candidate ZIP (the previous Portable ZIP is preserved)...
if exist "YouTolmach_Portable_Compact.zip" del /q "YouTolmach_Portable_Compact.zip"
powershell -NoProfile -ExecutionPolicy Bypass -Command "Compress-Archive -Path 'YouTolmach_Portable_Compact\\*' -DestinationPath 'YouTolmach_Portable_Compact.zip' -CompressionLevel Optimal"
if errorlevel 1 goto failed

echo.
echo BUILD COMPLETE:
echo Folder: %~dp0YouTolmach_Portable_Compact
echo ZIP:    %~dp0YouTolmach_Portable_Compact.zip
echo.
echo IMPORTANT: This package has passed file-presence checks only.
echo Run YouTolmach.exe on a clean Windows 10/11 x64 PC and perform
echo the documented integration tests before publishing it.
pause
exit /b 0

:missingdocs
echo ERROR: required documentation files are missing beside BUILD_PORTABLE.bat.
echo Download the updated source folder from GitHub before building.
goto failed

:missing
echo ERROR: one or more required runtime components are missing in "%PAYLOAD%".
echo The package was NOT marked as complete.
goto failed

:failed
echo.
echo BUILD FAILED. Portable.new may contain an incomplete build.
pause
exit /b 1
