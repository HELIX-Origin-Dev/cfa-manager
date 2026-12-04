#Requires -Version 7.0
<#
.SYNOPSIS
    Action dispatcher for CFA Exclusion Manager (PowerShell 7.x).
.DESCRIPTION
    Executes a single catalog action and returns one structured result object.
    Loaded in-process by scripts\menu.ps1 for standard-user and dry-run TUI
    actions, or launched elevated as a standalone process for TUI/CLI actions
    that require Administrator.
.PARAMETER Action
    Catalog action ID (for example smart-scan, remove-app, or export-backup).
.PARAMETER DryRun
    Preview changes without writing Defender preferences.
.PARAMETER NoPause
    Skip the trailing "Press Enter" prompt (used for in-process TUI dispatch).
.PARAMETER Yes
    Skip confirmation prompts for mutating actions.
.PARAMETER NoPrompt
    Suppress optional interactive prompts where supported.
.PARAMETER Path
    Target path for scan-path, add-app, remove-app, export-backup, or import-backup.
.PARAMETER ConfigPath
    Alternate config.ini path.
.PARAMETER LogPath
    Explicit log file path. Initializes logging when not already enabled.
.PARAMETER BaseDir
    Repository root containing config.ini, logs\, and backups\.
.PARAMETER Standalone
    Set by the menu when running in a separate elevated process; enables a
    non-zero process exit code when the action fails.
#>
param(
    [Parameter(Mandatory)]
    [string]$Action,

    [switch]$DryRun,
    [switch]$NoPause,
    [switch]$Yes,
    [switch]$NoPrompt,

    [string]$Path = '',
    [string]$ConfigPath = '',
    [string]$LogPath = '',
    [string]$BaseDir = '',

    [string]$ScheduleTaskName = '',
    [string]$ScheduleFrequency = '',
    [string]$ScheduleTime = '',
    [string]$ScheduleDaysOfWeek = '',
    [int]$DiffPreviewLimit = -1,
    [switch]$VerifyBackupChecksums,
    [switch]$NoVerifyBackupChecksums,
    [switch]$Interactive,

    [switch]$Standalone
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

# ----------------------------------------------------------------------------
# Resolve layout and load modules into this script's own scope. Logger state is
# global and guarded, so re-loading never wipes an active diagnostic session.
# ----------------------------------------------------------------------------
$ScriptsDir = Split-Path -Path $PSScriptRoot -Parent
if ([string]::IsNullOrWhiteSpace($BaseDir)) {
    $BaseDir = Split-Path -Path $ScriptsDir -Parent
}
if ([string]::IsNullOrWhiteSpace($ConfigPath)) {
    $ConfigPath = Join-Path -Path $BaseDir -ChildPath 'config.ini'
}

. (Join-Path -Path $ScriptsDir -ChildPath 'config.ps1')
. (Join-Path -Path $ScriptsDir -ChildPath 'logger.ps1')
. (Join-Path -Path $ScriptsDir -ChildPath 'tui.ps1')
. (Join-Path -Path $ScriptsDir -ChildPath 'cfa_core.ps1')

if (-not [string]::IsNullOrWhiteSpace($LogPath) -and -not (Test-CfaLogEnabled)) {
    [void](Initialize-CfaLogger -BaseDir $BaseDir -CustomLogPath $LogPath -RetentionDays 14)
}

$Config = Get-CfaConfig -ConfigPath $ConfigPath

if ($VerifyBackupChecksums) { $Config.VerifyBackupChecksums = $true }
if ($NoVerifyBackupChecksums) { $Config.VerifyBackupChecksums = $false }
if ($DiffPreviewLimit -ge 0) {
    $Config.DiffPreviewLimit = [Math]::Max(0, [Math]::Min(200, $DiffPreviewLimit))
}

$scheduleDays = @()
if (-not [string]::IsNullOrWhiteSpace($ScheduleDaysOfWeek)) {
    $scheduleDays = @($ScheduleDaysOfWeek)
}

$result = $null
try {
    switch ($Action) {
        'smart-scan'    { $result = Invoke-CfaSmartScan   -Config $Config -DryRun:$DryRun -Yes:$Yes }
        'scan-path'     { $result = Invoke-CfaScanPath    -Config $Config -Path $Path -DryRun:$DryRun -Yes:$Yes }
        'add-app'       { $result = Invoke-CfaAddApp      -Config $Config -Path $Path -DryRun:$DryRun -Yes:$Yes }
        'list-apps'     { $result = Invoke-CfaListApps    -Config $Config -NoPrompt:$NoPrompt }
        'remove-app'    { $result = Invoke-CfaRemoveApp   -Config $Config -Path $Path -DryRun:$DryRun -Yes:$Yes -NoPrompt:$NoPrompt }
        'clear-apps'    { $result = Invoke-CfaClearApps   -Config $Config -DryRun:$DryRun -Yes:$Yes }
        'export-backup' { $result = Invoke-CfaExportBackup -Config $Config -BaseDir $BaseDir -Path $Path -DryRun:$DryRun }
        'import-backup' { $result = Invoke-CfaImportBackup -Config $Config -BaseDir $BaseDir -Path $Path -DryRun:$DryRun -Yes:$Yes }
        'cfa-status'      { $result = Show-CfaStatusReport }
        'policy-report'   { $result = Show-CfaPolicyReport -Config $Config }
        'config-info'     { $result = Show-CfaConfigInfo   -Config $Config -BaseDir $BaseDir }
        'log-info'        { $result = Show-CfaLogInfo      -Config $Config -BaseDir $BaseDir -LogPath $LogPath }
        'schedule-install' { $result = Invoke-CfaScheduleInstall -Config $Config -BaseDir $BaseDir -DryRun:$DryRun -Yes:$Yes `
                -TaskName $ScheduleTaskName -Frequency $ScheduleFrequency -Time $ScheduleTime -DaysOfWeek $scheduleDays -Interactive:$Interactive }
        'schedule-remove'  { $result = Invoke-CfaScheduleRemove  -Config $Config -DryRun:$DryRun -Yes:$Yes `
                -TaskName $ScheduleTaskName -Interactive:$Interactive }
        'schedule-status'  { $result = Show-CfaScheduleStatus    -Config $Config -BaseDir $BaseDir `
                -TaskName $ScheduleTaskName -Frequency $ScheduleFrequency -Time $ScheduleTime -DaysOfWeek $scheduleDays }
        default {
            throw "Unknown action ID: '$Action'. Run --list to view valid action IDs."
        }
    }
}
catch {
    Write-CfaLog -Level 'ERROR' -Message "Action '$Action' threw: $($_.Exception.Message)"
    Write-Host ''
    Write-Host ("  [ERROR] {0}" -f $_.Exception.Message) -ForegroundColor Red
    $result = New-CfaActionResult -Action $Action -DryRun ([bool]$DryRun) `
        -Message $_.Exception.Message -Kind 'err'
}

if ($null -eq $result) {
    $result = New-CfaActionResult -Action $Action -DryRun ([bool]$DryRun) `
        -Message 'Action completed' -Kind 'info'
}

if (-not $NoPause) {
    $canPause = $true
    try {
        if ([Console]::IsInputRedirected) { $canPause = $false }
    }
    catch {
        $canPause = $false
    }

    if ($canPause) {
        Write-Host ''
        Write-Host '  Press Enter to close...' -NoNewline -ForegroundColor DarkGray
        [void](Read-Host)
    }
}

if ($Standalone) {
    $code = if ($result.Kind -eq 'err') { 1 } else { 0 }
    exit $code
}

return $result
