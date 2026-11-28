@echo off
chcp 65001 >nul
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0sync.ps1" %*
if errorlevel 1 (
    echo.
    echo [ERROR] Sync failed. Please review the output above.
    pause
    exit /b 1
)
echo.
pause
