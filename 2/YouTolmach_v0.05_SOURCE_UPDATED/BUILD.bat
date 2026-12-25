@echo off
setlocal
cd /d "%~dp0"
echo YouTolmach v0.05 - Portable build
echo.
call "%~dp0BUILD_PORTABLE.bat"
exit /b %errorlevel%
