@echo off
REM Double-click launcher for deploy-artillery.ps1.
setlocal
pushd "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-artillery.ps1" %*
set RC=%ERRORLEVEL%
popd
echo.
if not "%RC%"=="0" echo *** deploy-artillery exited with code %RC% ***
pause
exit /b %RC%
