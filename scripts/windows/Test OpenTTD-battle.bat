@echo off
REM Sync any changed mod files from Unraid, then launch OpenTTD.
pushd "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%CD%\deploy-and-launch.ps1"
popd
echo.
pause
