@echo off
REM Double-click launcher: REPORT-ONLY scan for stray Warworks GRF / GS
REM artefacts across every OpenTTD data location on this PC (Bananas
REM downloads, OneDrive Documents, portable/install dir, %APPDATA%,
REM Steam). Deletes nothing - just shows what is where, so you can find
REM the "old GRF I can't override". To purge, run Deploy latest Stage 2.
setlocal
pushd "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0scan-warworks.ps1" %*
set RC=%ERRORLEVEL%
popd
echo.
if not "%RC%"=="0" echo *** scan exited with code %RC% ***
pause
exit /b %RC%
