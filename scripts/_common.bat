@echo off
REM ============================================================================
REM Shared helper routines for CFA Exclusion Manager scripts.
REM Usage:
REM   call "%~dp0_common.bat" find_pwsh
REM     -> sets CFA_PS_EXE (PowerShell 7 pwsh.exe) and CFA_PS_IS_PWSH=1
REM   call "%~dp0_common.bat" require_admin "%~f0" [optional_args]
REM     -> returns 0 when already elevated, 99 after launching an elevated copy,
REM        or 1 when elevation failed / was declined
REM   call "%~dp0_common.bat" banner "Window Title"
REM ============================================================================

if /i "%~1"=="require_admin" goto :require_admin
if /i "%~1"=="find_pwsh" goto :find_pwsh
if /i "%~1"=="banner" goto :banner
exit /b 0

:require_admin
if "%CFA_DRY_RUN%"=="1" (
    echo [DRY-RUN] Skipping UAC elevation for "%~2"
    exit /b 0
)
net session >nul 2>&1
if %errorlevel%==0 exit /b 0

set "CFA_TARGET=%~2"
set "CFA_TARGET_ARGS=%~3"
if not defined CFA_TARGET (
    echo [ERROR] No target script provided for elevation.
    exit /b 1
)

echo Requesting Administrator privileges via UAC...
call :find_pwsh
if not defined CFA_PS_EXE (
    echo [ERROR] PowerShell 7 ^(pwsh.exe^) was not found.
    pause
    exit /b 1
)

if defined CFA_TARGET_ARGS (
    "%CFA_PS_EXE%" -NoProfile -Command "try { Start-Process -FilePath $env:CFA_TARGET -ArgumentList $env:CFA_TARGET_ARGS -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
) else (
    "%CFA_PS_EXE%" -NoProfile -Command "try { Start-Process -FilePath $env:CFA_TARGET -Verb RunAs -ErrorAction Stop } catch { exit 1 }"
)
if errorlevel 1 (
    echo.
    echo [CANCELLED] Administrator elevation was declined or failed.
    if not "%CFA_NO_PAUSE%"=="1" timeout /t 3 /nobreak >nul
    exit /b 1
)
exit /b 99

:find_pwsh
set "CFA_PS_EXE="
set "CFA_PS_IS_PWSH=0"

for /f "delims=" %%I in ('where pwsh.exe 2^>nul') do (
    if not defined CFA_PS_EXE (
        set "CFA_PS_EXE=%%I"
        set "CFA_PS_IS_PWSH=1"
    )
)

if not defined CFA_PS_EXE (
    if exist "%ProgramFiles%\PowerShell\7\pwsh.exe" (
        set "CFA_PS_EXE=%ProgramFiles%\PowerShell\7\pwsh.exe"
        set "CFA_PS_IS_PWSH=1"
    )
)

if not defined CFA_PS_EXE (
    for /f "delims=" %%I in ('where pwsh-preview.exe 2^>nul') do (
        if not defined CFA_PS_EXE (
            set "CFA_PS_EXE=%%I"
            set "CFA_PS_IS_PWSH=1"
        )
    )
)
exit /b 0

:banner
setlocal enabledelayedexpansion
set "CFA_TITLE=%~2"
title !CFA_TITLE!
cls
echo.
echo   !CFA_TITLE!
echo   --------------------------------------------------------------------------
echo.
endlocal
exit /b 0
