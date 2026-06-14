@echo off
REM Double-click launcher for deploy-stage2.ps1.
setlocal
pushd "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-stage2.ps1" %*
set RC=%ERRORLEVEL%
popd
echo.
if not "%RC%"=="0" echo *** deploy-stage2 exited with code %RC% ***
pause
exit /b %RC%
