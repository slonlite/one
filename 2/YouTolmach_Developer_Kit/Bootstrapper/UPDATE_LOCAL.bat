@echo off
setlocal
chcp 65001 >nul
if "%~4"=="" (
  echo.
  echo YouTolmach - локальное тестирование обновления поверх установки
  echo.
  echo Использование:
  echo   UPDATE_LOCAL.bat "Папка YouTolmach" "manifest.update.json" SHA256 "Папка с ZIP"
  echo.
  echo Пример:
  echo   UPDATE_LOCAL.bat "D:\YouTolmach_Test" "D:\Update\manifest.update.json" ^<SHA256^> "D:\Update\Packages"
  echo.
  pause
  exit /b 2
)
powershell.exe -NoLogo -NoProfile -ExecutionPolicy Bypass -File "%~dp0UPDATE_PORTABLE.ps1" -InstallDirectory "%~1" -ManifestPath "%~2" -ManifestSha256 "%~3" -PackageDirectory "%~4" -Confirm
set "RESULT=%ERRORLEVEL%"
echo.
if not "%RESULT%"=="0" (
  echo Обновление завершилось с ошибкой. Проверьте сообщение выше и резервную папку .YouTolmach_Update.
) else (
  echo Обновление завершено. Резервную копию пока не удаляйте.
)
pause
exit /b %RESULT%
