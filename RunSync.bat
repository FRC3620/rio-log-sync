@echo off
:: ============================================================
::  RunSync.bat  —  Easy launcher for Sync-RoboRIOLogs.ps1
::  Place this .bat in the same folder as the .ps1 file.
::  Double-click to run, or call from Task Scheduler.
:: ============================================================

title RoboRIO Log Sync
setlocal EnableDelayedExpansion

:: ── Configuration — edit these, or leave CHANGE_ME and       ──
:: ── you will be prompted on first run.                       ──
set TEAM_NUMBER=XXXX
set LOCAL_LOG_DIR=CHANGE_ME
set SSH_KEY=

:: Set DELETE_AFTER=1 to always delete after copy (no prompt)
set DELETE_AFTER=0

:: ─────────────────────────────────────────────────────────────
:: Do not edit below this line
:: ─────────────────────────────────────────────────────────────

set SCRIPT_DIR=%~dp0
set PS_SCRIPT=%SCRIPT_DIR%Sync-RoboRIOLogs.ps1
set THIS_BAT=%~f0

if not exist "%PS_SCRIPT%" (
    echo.
    echo  ERROR: Cannot find Sync-RoboRIOLogs.ps1
    echo  Expected: %PS_SCRIPT%
    echo.
    pause
    exit /b 1
)

:: ── Prompt for team number if not configured ─────────────────
if "%TEAM_NUMBER%"=="XXXX" (
    echo.
    echo  ============================================
    echo   RoboRIO Log Sync -- First-Run Setup
    echo  ============================================
    echo.
    echo  Team number is not configured.
    set /p TEAM_NUMBER= Enter your FRC team number: 
    if "!TEAM_NUMBER!"=="" (
        echo  ERROR: Team number cannot be blank.
        pause
        exit /b 1
    )
    call :SaveSetting "TEAM_NUMBER=XXXX" "TEAM_NUMBER=!TEAM_NUMBER!"
    echo  Team number saved to %THIS_BAT%
)

:: ── Prompt for log directory if not configured ───────────────
if "%LOCAL_LOG_DIR%"=="CHANGE_ME" (
    echo.
    echo  ============================================
    echo   RoboRIO Log Sync -- Storage Location
    echo  ============================================
    echo.
    echo  No local log directory is configured for this laptop.
    echo  Where should robot log files be saved?
    echo.
    echo  Examples:
    echo    D:\RobotLogs
    echo    C:\Users\drive\Documents\RobotLogs
    echo.
    set /p NEW_DIR= Enter full path for log storage: 
    if "!NEW_DIR!"=="" (
        echo  ERROR: Path cannot be blank.
        pause
        exit /b 1
    )
    set LOCAL_LOG_DIR=!NEW_DIR!

    echo.
    set /p SAVE_IT= Save this path to RunSync.bat for next time? [Y/N]: 
    if /i "!SAVE_IT!"=="Y" (
        call :SaveSetting "LOCAL_LOG_DIR=CHANGE_ME" "LOCAL_LOG_DIR=!NEW_DIR!"
        echo  Path saved to %THIS_BAT%
    ) else (
        echo  Path will be used this run only. You will be asked again next time.
    )
    echo.
)

:: ── Derive RoboRIO hostname ───────────────────────────────────
set ROBORIO_HOST=roborio-%TEAM_NUMBER%-frc.local

:: ── Build PowerShell arguments ────────────────────────────────
set PS_ARGS=-RoboRIOHost "%ROBORIO_HOST%" -LocalDir "%LOCAL_LOG_DIR%"

if not "%SSH_KEY%"=="" set PS_ARGS=%PS_ARGS% -SshKeyPath "%SSH_KEY%"
if "%DELETE_AFTER%"=="1" set PS_ARGS=%PS_ARGS% -DeleteAfterCopy

:: ── Run ───────────────────────────────────────────────────────
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%PS_SCRIPT%" %PS_ARGS%

echo.
echo ============================================
echo  Sync complete.  Press any key to close.
echo ============================================
pause
endlocal
exit /b 0

:: ── Subroutine: replace a line in this .bat file ─────────────
:SaveSetting
:: %1 = old text to find (exact match of the set line)
:: %2 = new text to replace it with
set "OLD_LINE=%~1"
set "NEW_LINE=%~2"
set "TMPFILE=%TEMP%\runsync_tmp.bat"

(for /f "delims=" %%L in ('type "%THIS_BAT%"') do (
    set "LINE=%%L"
    if "!LINE!"=="!OLD_LINE!" (
        echo !NEW_LINE!
    ) else (
        echo !LINE!
    )
)) > "%TMPFILE%"

move /y "%TMPFILE%" "%THIS_BAT%" >nul
exit /b 0
