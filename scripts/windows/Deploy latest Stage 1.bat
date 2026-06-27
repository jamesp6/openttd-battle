@echo off
REM Double-click launcher: deploy the LATEST stage-1.* release build.
REM Finds the highest stage-1.* folder in the Unraid release area,
REM deploys it, launches OpenTTD. Forwards extra args (e.g. -Tar, -NoLaunch).
setlocal
pushd "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-latest.ps1" -Stage 1 %*
set RC=%ERRORLEVEL%
popd
echo.
if not "%RC%"=="0" echo *** deploy-latest (Stage 1) exited with code %RC% ***
pause
exit /b %RC%
