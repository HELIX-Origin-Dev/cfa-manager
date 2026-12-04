<#
.SYNOPSIS
    Optional daily diagnostic logger for CFA Exclusion Manager (PowerShell 7.x).
.DESCRIPTION
    Writes timestamped SESSION START / SESSION END entries to a local daily log
    and prunes daily logs older than RetentionDays (default: 14). Logging is
    enabled on demand by the interactive 'L' toggle, the --log CLI flag, or the
    EnableLogging key in config.ini.

    Logger state lives in the Global scope so a single initialized session is
    shared by the interactive menu and the in-process action dispatcher.
#>

if (-not (Get-Variable -Name CfaLogEnabled -Scope Global -ErrorAction SilentlyContinue)) {
    $global:CfaLogEnabled = $false
}
if (-not (Get-Variable -Name CfaLogPath -Scope Global -ErrorAction SilentlyContinue)) {
    $global:CfaLogPath = $null
}

function Initialize-CfaLogger {
    [CmdletBinding()]
    param(
        [string]$BaseDir,
        [string]$CustomLogPath = '',
        [int]$RetentionDays = 14
    )

    if (-not [string]::IsNullOrWhiteSpace($CustomLogPath)) {
        $global:CfaLogPath = $CustomLogPath
        $logDir = Split-Path -Path $CustomLogPath -Parent
    }
    else {
        $logDir = Join-Path $BaseDir 'logs'
        $stamp  = (Get-Date).ToString('yyyy-MM-dd')
        $global:CfaLogPath = Join-Path $logDir "cfa-manager-$stamp.log"
    }

    if ($logDir -and -not (Test-Path -LiteralPath $logDir)) {
        New-Item -ItemType Directory -Path $logDir -Force | Out-Null
    }

    # Prune rotated daily logs older than RetentionDays when using the default logs\ directory.
    # RetentionDays <= 0 disables pruning, matching BackupRetentionDays semantics.
    if ([string]::IsNullOrWhiteSpace($CustomLogPath) -and (Test-Path -LiteralPath $logDir) -and $RetentionDays -gt 0) {
        $cutoff = (Get-Date).AddDays(-$RetentionDays)
        Get-ChildItem -LiteralPath $logDir -Filter 'cfa-manager-*.log' -File -ErrorAction SilentlyContinue |
            Where-Object { $_.LastWriteTime -lt $cutoff } |
            Remove-Item -Force -ErrorAction SilentlyContinue
    }

    $global:CfaLogEnabled = $true
    Write-CfaLog -Level 'INFO' -Message ("SESSION START | PS=$($PSVersionTable.PSVersion) | BaseDir=$BaseDir")
    return $global:CfaLogPath
}

function Write-CfaLog {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$Message,

        [ValidateSet('INFO', 'WARN', 'ERROR', 'DEBUG', 'ADD', 'REMOVE', 'SKIP')]
        [string]$Level = 'INFO'
    )

    if (-not $global:CfaLogEnabled -or [string]::IsNullOrWhiteSpace($global:CfaLogPath)) {
        return
    }

    $ts = (Get-Date).ToString('yyyy-MM-dd HH:mm:ss.fff')
    $line = "[$ts] [$Level] $Message"
    try {
        Add-Content -LiteralPath $global:CfaLogPath -Value $line -Encoding UTF8
    }
    catch {
        # Never fail an action because of a log write issue.
    }
}

function Close-CfaLogger {
    [CmdletBinding()]
    param([int]$ExitCode = 0)

    if (-not $global:CfaLogEnabled) {
        return
    }

    Write-CfaLog -Level 'INFO' -Message "SESSION END | ExitCode=$ExitCode"
    $global:CfaLogEnabled = $false
}

function Test-CfaLogEnabled {
    return [bool]$global:CfaLogEnabled
}

function Get-CfaLogPath {
    return $global:CfaLogPath
}
