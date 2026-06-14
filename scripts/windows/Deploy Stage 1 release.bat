@echo off
REM Double-click launcher for deploy-stage1.ps1.
REM Runs the .ps1 next to this .bat (so it works from any path, including UNC).
REM Forwards extra args - e.g. drag-and-drop a release name, or call from a
REM shortcut with `-Release stage-1.12`.
setlocal
pushd "%~dp0"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0deploy-stage1.ps1" %*
set RC=%ERRORLEVEL%
popd
echo.
if not "%RC%"=="0" echo *** deploy-stage1 exited with code %RC% ***
pause
exit /b %RC%
