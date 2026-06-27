@echo off
REM Double-click launcher: deploy the LATEST stage-2.* release build.
REM Finds the highest stage-2.* folder in the Unraid release area,
REM deploys it, launches OpenTTD. Forwards extra args (e.g. -Tar, -NoLaunch).
setlocal
pushd "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-latest.ps1" -Stage 2 %*
set RC=%ERRORLEVEL%
popd
echo.
if not "%RC%"=="0" echo *** deploy-latest (Stage 2) exited with code %RC% ***
pause
exit /b %RC%
