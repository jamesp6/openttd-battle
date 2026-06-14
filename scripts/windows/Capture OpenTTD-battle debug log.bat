@echo off
REM Same as the regular Test bat, but launches OpenTTD with
REM `-d script=4` and tees stderr/stdout to a timestamped log on the
REM Unraid share at \\192.168.178.101\documents\code\openttd-battle\
REM debug-logs\.
REM
REM Use this when you hit a bug the dev box needs to diagnose. Quit
REM OpenTTD when you're done reproducing — the log closes itself.
pushd "%~dp0"
powershell -NoProfile -ExecutionPolicy Bypass -File "%CD%\deploy-and-launch.ps1" -Capture
popd
echo.
pause
