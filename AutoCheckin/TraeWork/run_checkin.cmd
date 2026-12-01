@echo off
setlocal

REM ============================================
REM TRAE daily auto check-in - manual entry
REM
REM Usage:
REM   run_checkin.cmd          run manually, show result and stay open
REM   run_checkin.cmd -q       silent, exits immediately
REM
REM Backend: trae_task.ps1 -> vendor\trae-checkin\trae_checkin.py
REM Note: checkin.js was removed on 2026-12-01. It only read the accessToken
REM       (no refresh) so it broke every 14 days, and its hardcoded node paths
REM       pointed at the retired "TRAE SOLO CN" install directory.
REM ============================================

set "PS_EXE=C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe"
set "TASK=%~dp0trae_task.ps1"

if not exist "%TASK%" (
  echo ERROR: trae_task.ps1 not found next to this script.
  pause
  exit /b 1
)

if /i "%~1"=="-q" (
  "%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%TASK%"
  exit /b %errorlevel%
)

"%PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%TASK%"
echo.
echo Press any key to close...
pause>nul
endlocal
