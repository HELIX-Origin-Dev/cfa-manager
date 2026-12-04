@echo off
setlocal
REM ============================================================================
REM CFA Exclusion Manager - Windows Defender Controlled Folder Access toolkit.
REM
REM Usage:
REM   CFAManager.bat
REM       Launch the interactive PowerShell 7 TUI (elevates per action as needed).
REM   CFAManager.bat --run <action-id> [--dry-run] [--no-pause] [--log [path]]
REM       Run an action directly without showing the interactive menu.
REM   CFAManager.bat --search <query>
REM       Filter actions by keyword, module, or action ID.
REM   CFAManager.bat --list
REM       List all modules and CLI action IDs.
REM   CFAManager.bat --help
REM       Show full CLI help and examples.
REM ============================================================================

set "BASE_DIR=%~dp0"
if "%BASE_DIR:~-1%"=="\" set "BASE_DIR=%BASE_DIR:~0,-1%"

REM Ensure UTF-8 so box-drawing glyphs render crisply in Windows Terminal/conhost.
chcp 65001 >nul 2>&1

set "ENTRY_SCRIPT=%BASE_DIR%\scripts\menu.ps1"

if not exist "%ENTRY_SCRIPT%" (
    echo [ERROR] Missing entry script: "%ENTRY_SCRIPT%"
    if "%~1"=="" pause
    exit /b 1
)

call "%BASE_DIR%\scripts\_common.bat" find_pwsh
if not defined CFA_PS_EXE (
    echo [ERROR] PowerShell 7 ^(pwsh.exe^) was not found.
    echo Install PowerShell 7 via: winget install --id Microsoft.PowerShell --source winget
    if "%~1"=="" pause
    exit /b 1
)
if not "%CFA_PS_IS_PWSH%"=="1" (
    echo [ERROR] PowerShell 7 ^(pwsh.exe^) is required. Windows PowerShell 5.1 is not supported.
    if "%~1"=="" pause
    exit /b 1
)

REM The TUI starts as a standard user. Actions that need Administrator rights
REM elevate individually inside menu.ps1; CLI actions follow the same rule.

"%CFA_PS_EXE%" -NoProfile -ExecutionPolicy Bypass -File "%ENTRY_SCRIPT%" -BaseDir "%BASE_DIR%" %*
set "EXIT_CODE=%errorlevel%"
if "%~1"=="" if not "%EXIT_CODE%"=="0" (
    echo.
    echo [ERROR] CFA Exclusion Manager exited with code %EXIT_CODE%.
    pause
)
endlocal & exit /b %EXIT_CODE%
