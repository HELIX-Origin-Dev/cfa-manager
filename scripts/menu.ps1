#Requires -Version 7.0
<#
.SYNOPSIS
    Unified PowerShell 7 CLI dispatcher and interactive TUI for CFA Exclusion Manager.
.DESCRIPTION
    Backed by scripts\catalog.ps1 (including optional pluggable packs under
    scripts\modules\*.ps1). With no flags it launches a compact, keyboard-driven
    TUI with '/' live search plus live Dry-Run ('D') and Log ('L') toggles.
    The menu runs as a standard user and elevates individual ADMIN actions.
    With CLI flags it executes or filters actions directly without the menu.
#>
param(
    [string]$BaseDir = (Split-Path -Path $PSScriptRoot -Parent),

    [Parameter(ValueFromRemainingArguments = $true)]
    [string[]]$CliArgs = @()
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

try {
    [Console]::OutputEncoding = [System.Text.UTF8Encoding]::new($false)
    [Console]::InputEncoding  = [System.Text.UTF8Encoding]::new($false)
}
catch {
    # Ignore console encoding errors in redirected / non-interactive hosts.
}

$ScriptsDir = Join-Path -Path $BaseDir -ChildPath 'scripts'
$Dispatcher = Join-Path -Path $ScriptsDir -ChildPath 'ps\cfa.ps1'

. (Join-Path -Path $ScriptsDir -ChildPath 'catalog.ps1')
. (Join-Path -Path $ScriptsDir -ChildPath 'config.ps1')
. (Join-Path -Path $ScriptsDir -ChildPath 'logger.ps1')
. (Join-Path -Path $ScriptsDir -ChildPath 'tui.ps1')
. (Join-Path -Path $ScriptsDir -ChildPath 'cfa_core.ps1')

function Test-CfaAdmin {
    $identity  = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = [Security.Principal.WindowsPrincipal]::new($identity)
    return $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

function Get-CfaPwshPath {
    try {
        return (Get-Process -Id $PID).Path
    }
    catch {
        return 'pwsh.exe'
    }
}

function Quote-CfaArg {
    param([string]$Value)
    if ($null -eq $Value) { return '""' }
    if ($Value -match '[\s"]') {
        return '"' + ($Value -replace '"', '\"') + '"'
    }
    return $Value
}

# ============================================================================
# CLI argument parsing
# ============================================================================
$opt = @{
    Mode          = $null
    TargetId      = ''
    SearchQuery   = ''
    DryRun        = $false
    NoPause       = $false
    EnableLog     = $false
    CustomLogPath = ''
    ConfigPath    = ''
    Path          = ''
    Yes           = $false
    Elevate       = $false
    TaskName      = ''
    Frequency     = ''
    Time          = ''
    Days          = ''
    DiffLimit     = -1
    VerifyChecksums = $null
}

if ($CliArgs.Count -gt 0) {
    for ($i = 0; $i -lt $CliArgs.Count; $i++) {
        $arg = $CliArgs[$i]
        switch -Regex ($arg) {
            '^(--help|-h|-help|/\?)$' {
                $opt.Mode = 'help'
            }
            '^(--list|-l|-list)$' {
                $opt.Mode = 'list'
            }
            '^(--search|-s|--find|-search)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <query> after $arg. Example: --search browser")
                    exit 2
                }
                $opt.Mode = 'search'
                $opt.SearchQuery = $CliArgs[++$i]
            }
            '^(--run|-r|-run|-action)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <action-id> after $arg. Run with --list to see valid IDs.")
                    exit 2
                }
                $opt.Mode = 'run'
                $opt.TargetId = $CliArgs[++$i]
            }
            '^(--export|-export)$' {
                $opt.Mode = 'run'
                $opt.TargetId = 'export-backup'
                if ((($i + 1) -lt $CliArgs.Count) -and (-not $CliArgs[$i + 1].StartsWith('-'))) {
                    $opt.Path = $CliArgs[++$i]
                }
            }
            '^(--import|-import)$' {
                $opt.Mode = 'run'
                $opt.TargetId = 'import-backup'
                if ((($i + 1) -lt $CliArgs.Count) -and (-not $CliArgs[$i + 1].StartsWith('-'))) {
                    $opt.Path = $CliArgs[++$i]
                }
            }
            '^(--policy-report|-policy-report)$' {
                $opt.Mode = 'run'
                $opt.TargetId = 'policy-report'
            }
            '^(--schedule-status|-schedule-status)$' {
                $opt.Mode = 'run'
                $opt.TargetId = 'schedule-status'
            }
            '^(--schedule-install|-schedule-install)$' {
                $opt.Mode = 'run'
                $opt.TargetId = 'schedule-install'
            }
            '^(--schedule-remove|-schedule-remove)$' {
                $opt.Mode = 'run'
                $opt.TargetId = 'schedule-remove'
            }
            '^(--task-name|-taskname)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <name> after $arg.")
                    exit 2
                }
                $opt.TaskName = $CliArgs[++$i].Trim()
            }
            '^(--frequency|-frequency|--schedule-frequency|-schedulefrequency)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <Daily|Weekly> after $arg.")
                    exit 2
                }
                $value = $CliArgs[++$i].Trim()
                if ($value -notmatch '^(daily|weekly)$') {
                    [Console]::Error.WriteLine("[ERROR] Invalid frequency '$value'. Use Daily or Weekly.")
                    exit 2
                }
                $opt.Frequency = (Get-Culture).TextInfo.ToTitleCase($value.ToLowerInvariant())
            }
            '^(--time|-time|--schedule-time|-scheduletime)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <HH:mm> after $arg.")
                    exit 2
                }
                $value = $CliArgs[++$i].Trim()
                if ($value -notmatch '^([01]\d|2[0-3]):[0-5]\d$') {
                    [Console]::Error.WriteLine("[ERROR] Invalid time '$value'. Use 24-hour HH:mm (for example 03:00).")
                    exit 2
                }
                $opt.Time = $value
            }
            '^(--days|-days|--schedule-days|--schedule-days-of-week|-scheduledays)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <comma-separated days> after $arg.")
                    exit 2
                }
                $value = $CliArgs[++$i].Trim()
                try {
                    $parsedDays = @(ConvertTo-CfaScheduleDays -Value @($value))
                    if ($parsedDays.Count -eq 0) { throw 'No valid days were supplied.' }
                    $opt.Days = ($parsedDays -join ',')
                }
                catch {
                    [Console]::Error.WriteLine("[ERROR] $($_.Exception.Message)")
                    exit 2
                }
            }
            '^(--diff-limit|-difflimit)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <0-200> after $arg.")
                    exit 2
                }
                $parsed = 0
                if (-not [int]::TryParse($CliArgs[$i + 1], [ref]$parsed) -or $parsed -lt 0 -or $parsed -gt 200) {
                    [Console]::Error.WriteLine("[ERROR] Invalid --diff-limit '$($CliArgs[$i + 1])'. Use an integer from 0 to 200.")
                    exit 2
                }
                $opt.DiffLimit = $parsed
                $i++
            }
            '^(--verify-checksums|-verifychecksums)$' {
                $opt.VerifyChecksums = $true
            }
            '^(--no-verify-checksums|-noverifychecksums)$' {
                $opt.VerifyChecksums = $false
            }
            '^(--path|-path)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <path> after $arg.")
                    exit 2
                }
                $opt.Path = $CliArgs[++$i]
            }
            '^(--config|-config)$' {
                if (($i + 1) -ge $CliArgs.Count) {
                    [Console]::Error.WriteLine("[ERROR] Missing <config.ini path> after $arg.")
                    exit 2
                }
                $opt.ConfigPath = $CliArgs[++$i]
            }
            '^(--no-pause|-nopause)$' {
                $opt.NoPause = $true
            }
            '^(--dry-run|-dryrun|--what-if|-whatif)$' {
                $opt.DryRun = $true
            }
            '^(--yes|-y|-yes)$' {
                $opt.Yes = $true
            }
            '^(--elevate|-elevate)$' {
                $opt.Elevate = $true
            }
            '^(--log|-log)$' {
                $opt.EnableLog = $true
                if ((($i + 1) -lt $CliArgs.Count) -and (-not $CliArgs[$i + 1].StartsWith('-'))) {
                    $opt.CustomLogPath = $CliArgs[++$i]
                }
            }
            default {
                [Console]::Error.WriteLine("[ERROR] Unknown argument: '$arg'. Run with --help for usage.")
                exit 2
            }
        }
    }
}

# ============================================================================
# Configuration & optional logging
# ============================================================================
$script:ConfigPath = if (-not [string]::IsNullOrWhiteSpace($opt.ConfigPath)) {
    $opt.ConfigPath
}
else {
    Join-Path -Path $BaseDir -ChildPath 'config.ini'
}

$script:Config = Get-CfaConfig -ConfigPath $script:ConfigPath
$script:DryRun = [bool]($opt.DryRun -or $script:Config.DryRun)

$shouldLog = [bool]$opt.EnableLog
if (-not $shouldLog -and $script:Config.EnableLogging -and ($null -eq $opt.Mode -or $opt.Mode -eq 'run')) {
    $shouldLog = $true
}
if ($shouldLog) {
    [void](Initialize-CfaLogger -BaseDir $BaseDir -CustomLogPath $opt.CustomLogPath -RetentionDays $script:Config.LogRetentionDays)
}

# ============================================================================
# CLI presentation helpers
# ============================================================================
function Show-CfaCliHelp {
    $c = $script:Theme
    @"
$($c.AccentB)CFA Exclusion Manager$($c.Reset) $($c.Muted)(Windows Defender Controlled Folder Access · PowerShell 7.x)$($c.Reset)

$($c.Bright)USAGE$($c.Reset)
  CFAManager.bat                                    Open interactive TUI menu (press '/' to search)
  CFAManager.bat --run <action-id> [options]        Run an action directly (no menu)
  CFAManager.bat --search <query>                   Search actions by keyword or ID
  CFAManager.bat --list                             List all modules & action IDs
  CFAManager.bat --export [path]                    Export CFA exclusions to JSON
  CFAManager.bat --import [path]                    Import CFA exclusions from JSON
  CFAManager.bat --policy-report                    Explain policy / Tamper Protection blockers
  CFAManager.bat --schedule-status [options]        Show scheduled auto-allow task status
  CFAManager.bat --schedule-install [options]       Install the auto-allow task
  CFAManager.bat --schedule-remove [options]        Remove the auto-allow task
  CFAManager.bat --help                             Show this help

$($c.Bright)OPTIONS$($c.Reset)
  --dry-run, --what-if      Preview changes without modifying Windows Defender
  --no-pause                Skip trailing pause prompts
  --log [path]              Enable diagnostic logging (default: logs\cfa-manager-YYYY-MM-DD.log)
  --config <path>           Use an alternate config.ini
  --path <path>             Target path for scan-path, add-app, remove-app, export, or import
  --yes                     Skip confirmation prompts
  --elevate                 Force per-action Administrator elevation
  --task-name <name>        Scheduled task name (default: CFA Exclusion Manager Auto-Allow)
  --frequency <f>           Daily or Weekly (default: Daily)
  --time <HH:mm>            24-hour start time (default: 03:00)
  --days <list>             Comma-separated days for Weekly (default: Sunday)
  --diff-limit <0-200>      Import diff preview lines (default: 20; 0 = counts only)
  --verify-checksums        Force SHA-256 manifest verification on import
  --no-verify-checksums     Skip manifest verification on import

$($c.Bright)EXAMPLES$($c.Reset)
  CFAManager.bat --list
  CFAManager.bat --search scan
  CFAManager.bat --run cfa-status
  CFAManager.bat --run smart-scan --dry-run
  CFAManager.bat --run scan-path --path "D:\Games\MyGame" --dry-run
  CFAManager.bat --run add-app --path "C:\Tools\app.exe"
  CFAManager.bat --run list-apps
  CFAManager.bat --policy-report
  CFAManager.bat --schedule-status
  CFAManager.bat --schedule-install --frequency Weekly --time 03:30 --days Saturday,Sunday --dry-run
  CFAManager.bat --schedule-install --yes
  CFAManager.bat --export
  CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --yes
  CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --no-verify-checksums --yes
"@ | Write-Output
}

function Show-CfaCliList {
    $c = $script:Theme
    $catalog = Get-CfaCatalog
    $total = ($catalog | ForEach-Object { $_.Items.Count } | Measure-Object -Sum).Sum

    Write-Host ''
    Write-Host ("  {0}CFA Exclusion Manager{1}  {2}({3} modules, {4} actions){1}" -f $c.AccentB, $c.Reset, $c.Muted, $catalog.Count, $total)

    foreach ($mod in $catalog) {
        $tag = if ($mod.Optional) { ' (Optional)' } else { '' }
        Write-Host ''
        Write-Host ("  {0}[{1}]{2} {3}{4}{5}{2}  {6}({7} actions){2}" -f $c.Accent, $mod.MenuKey, $c.Reset, $c.Bright, $mod.Name, $tag, $c.Muted, $mod.Items.Count)
        foreach ($item in $mod.Items) {
            $cleanLabel = ($item.Label -replace '\s*\(Admin\)\s*$', '').Trim()
            $adminCol = if ($item.RequiresAdmin) { "$($c.Amber)ADMIN$($c.Reset)" } else { '     ' }
            Write-Host ("      {0}{1,-22}{2}  {3}  {4}{5}{2}" -f $c.Accent, $item.Id, $c.Reset, $adminCol, $c.Text, $cleanLabel)
        }
    }
    Write-Host ''
}

function Show-CfaCliSearch {
    param([string]$Query)

    $c = $script:Theme
    $hits = @(Search-CfaCatalog -Query $Query)
    Write-Host ''
    Write-Host ("  {0}Search results for '{1}'{2}  {3}({4} match(es)){2}" -f $c.AccentB, $Query, $c.Reset, $c.Muted, $hits.Count)
    Write-Host ''
    if ($hits.Count -eq 0) {
        Write-Host ("  {0}No matching actions found. Run '--list' to browse all actions.{1}" -f $c.Muted, $c.Reset)
        Write-Host ''
        return
    }

    foreach ($h in $hits) {
        $item = $h.Item
        $cleanLabel = ($item.Label -replace '\s*\(Admin\)\s*$', '').Trim()
        $adminCol = if ($item.RequiresAdmin) { "$($c.Amber)ADMIN$($c.Reset)" } else { '     ' }
        Write-Host ("  {0}{1,-22}{2}  {3}  {4}{5,-38}{2}  {6}{7}{2}" -f $c.Accent, $item.Id, $c.Reset, $adminCol, $c.Text, $cleanLabel, $c.Dim, $h.ModuleName)
    }
    Write-Host ''
}

function Start-CfaElevatedDispatch {
    param(
        [string]$ActionId,
        [switch]$Interactive
    )

    $parts = @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass',
        '-File', (Quote-CfaArg $Dispatcher),
        '-Action', (Quote-CfaArg $ActionId),
        '-BaseDir', (Quote-CfaArg $BaseDir),
        '-ConfigPath', (Quote-CfaArg $script:ConfigPath),
        '-Standalone'
    )
    if ($script:DryRun) { $parts += '-DryRun' }
    if ($opt.Yes) { $parts += '-Yes' }
    if ($opt.NoPause) { $parts += '-NoPause' }
    if ($Interactive) { $parts += '-Interactive' }
    if (-not [string]::IsNullOrWhiteSpace($opt.Path)) {
        $parts += @('-Path', (Quote-CfaArg $opt.Path))
    }
    if (-not [string]::IsNullOrWhiteSpace($opt.TaskName)) {
        $parts += @('-ScheduleTaskName', (Quote-CfaArg $opt.TaskName))
    }
    if (-not [string]::IsNullOrWhiteSpace($opt.Frequency)) {
        $parts += @('-ScheduleFrequency', (Quote-CfaArg $opt.Frequency))
    }
    if (-not [string]::IsNullOrWhiteSpace($opt.Time)) {
        $parts += @('-ScheduleTime', (Quote-CfaArg $opt.Time))
    }
    if (-not [string]::IsNullOrWhiteSpace($opt.Days)) {
        $parts += @('-ScheduleDaysOfWeek', (Quote-CfaArg $opt.Days))
    }
    if ($opt.DiffLimit -ge 0) {
        $parts += @('-DiffPreviewLimit', [string]$opt.DiffLimit)
    }
    if ($opt.VerifyChecksums -eq $true) { $parts += '-VerifyBackupChecksums' }
    elseif ($opt.VerifyChecksums -eq $false) { $parts += '-NoVerifyBackupChecksums' }
    if (Test-CfaLogEnabled) {
        $parts += @('-LogPath', (Quote-CfaArg (Get-CfaLogPath)))
    }

    Write-Host '  Requesting Administrator privileges via UAC...' -ForegroundColor DarkGray
    try {
        $proc = Start-Process -FilePath (Get-CfaPwshPath) -ArgumentList ($parts -join ' ') `
            -Verb RunAs -Wait -PassThru -ErrorAction Stop
        return [int]$proc.ExitCode
    }
    catch {
        Write-Host '  [CANCELLED] Administrator elevation was declined or failed.' -ForegroundColor Yellow
        return 1
    }
}

function Invoke-CfaCliDispatch {
    param([hashtable]$Item)

    $actionId = if ($Item.ContainsKey('Action')) { $Item.Action } else { $Item.Id }
    $needsAdmin = [bool]$Item.RequiresAdmin

    # Dry-runs stay unelevated unless the operator explicitly forces elevation.
    $shouldElevate = $false
    if ($needsAdmin -and -not $script:DryRun) { $shouldElevate = $true }
    if ($opt.Elevate) { $shouldElevate = $true }

    if ($shouldElevate -and -not (Test-CfaAdmin)) {
        return (Start-CfaElevatedDispatch -ActionId $actionId)
    }

    $params = @{
        Action     = $actionId
        DryRun     = [bool]$script:DryRun
        NoPause    = [bool]$opt.NoPause
        Yes        = [bool]$opt.Yes
        NoPrompt   = [bool]$opt.NoPause
        Path       = [string]$opt.Path
        ConfigPath = $script:ConfigPath
        BaseDir    = $BaseDir
        ScheduleTaskName   = [string]$opt.TaskName
        ScheduleFrequency  = [string]$opt.Frequency
        ScheduleTime       = [string]$opt.Time
        ScheduleDaysOfWeek = [string]$opt.Days
        DiffPreviewLimit   = [int]$opt.DiffLimit
    }
    if ($opt.VerifyChecksums -eq $true) { $params.VerifyBackupChecksums = $true }
    elseif ($opt.VerifyChecksums -eq $false) { $params.NoVerifyBackupChecksums = $true }
    if (Test-CfaLogEnabled) { $params.LogPath = Get-CfaLogPath }

    $result = & $Dispatcher @params
    if ($null -ne $result -and $result.Kind -eq 'err') { return 1 }
    return 0
}

# ============================================================================
# CLI execution (help / list / search / run)
# ============================================================================
if ($opt.Mode -eq 'help') {
    Show-CfaCliHelp
    if (Test-CfaLogEnabled) { Close-CfaLogger -ExitCode 0 }
    exit 0
}

if ($opt.Mode -eq 'list') {
    Show-CfaCliList
    if (Test-CfaLogEnabled) { Close-CfaLogger -ExitCode 0 }
    exit 0
}

if ($opt.Mode -eq 'search') {
    Show-CfaCliSearch -Query $opt.SearchQuery
    if (Test-CfaLogEnabled) { Close-CfaLogger -ExitCode 0 }
    exit 0
}

if ($opt.Mode -eq 'run') {
    $exitCode = 0
    try {
        $item = Find-CfaAction -ActionId $opt.TargetId
        if (-not $item) {
            Write-CfaLog -Level 'ERROR' -Message "Unknown action ID: $($opt.TargetId)"
            [Console]::Error.WriteLine("[ERROR] Unknown action ID: '$($opt.TargetId)'. Run 'CFAManager.bat --list' to view valid IDs.")
            $exitCode = 2
        }
        else {
            $exitCode = Invoke-CfaCliDispatch -Item $item
        }
    }
    finally {
        if (Test-CfaLogEnabled) { Close-CfaLogger -ExitCode $exitCode }
    }
    exit $exitCode
}

# ============================================================================
# Interactive TUI (standard-user session; elevate individual actions as needed)
# ============================================================================
$Modules            = Get-CfaCatalog
$script:TotalActions = ($Modules | ForEach-Object { $_.Items.Count } | Measure-Object -Sum).Sum
$script:CfaStatus   = Get-CfaStatusSafe
$script:StatusToast = ''
$script:StatusKind  = 'info'
$script:CanReadKey  = $true
try {
    if ([Console]::IsInputRedirected -or [Console]::IsOutputRedirected) {
        $script:CanReadKey = $false
    }
}
catch {
    $script:CanReadKey = $false
}

function Set-CfaUiStatus {
    param(
        [string]$Message,
        [ValidateSet('info', 'ok', 'warn', 'err')]
        [string]$Kind = 'info'
    )
    $script:StatusToast = $Message
    $script:StatusKind  = $Kind
}

function Toggle-CfaLiveLog {
    if (-not (Test-CfaLogEnabled)) {
        $logPath = Initialize-CfaLogger -BaseDir $BaseDir -RetentionDays $script:Config.LogRetentionDays
        Set-CfaUiStatus -Message ("Diagnostic log ON ({0})" -f (Split-Path -Path $logPath -Leaf)) -Kind 'ok'
    }
    else {
        Close-CfaLogger -ExitCode 0
        Set-CfaUiStatus -Message 'Diagnostic log OFF' -Kind 'info'
    }
}

function Toggle-CfaLiveDryRun {
    $script:DryRun = -not $script:DryRun
    if ($script:DryRun) {
        Set-CfaUiStatus -Message 'Dry-Run ON (preview mode, zero Defender changes)' -Kind 'warn'
    }
    else {
        Set-CfaUiStatus -Message 'Dry-Run OFF (live execution mode)' -Kind 'info'
    }
}

function Get-CfaHeaderPills {
    $pills = [System.Collections.Generic.List[hashtable]]::new()
    $pills.Add(@{ Text = "PS $($PSVersionTable.PSVersion.Major).$($PSVersionTable.PSVersion.Minor)"; Style = 'Muted' })

    if (Test-CfaAdmin) {
        $pills.Add(@{ Text = 'ADMIN'; Style = 'AmberB' })
    }
    else {
        $pills.Add(@{ Text = 'STANDARD'; Style = 'Dim' })
    }

    if ($null -ne $script:CfaStatus) {
        switch ($script:CfaStatus.Mode) {
            1 { $pills.Add(@{ Text = 'CFA ON';    Style = 'Green' }) }
            2 { $pills.Add(@{ Text = 'CFA AUDIT'; Style = 'Amber' }) }
            default { $pills.Add(@{ Text = 'CFA OFF'; Style = 'Red' }) }
        }
    }

    if ($script:DryRun) { $pills.Add(@{ Text = 'DRY-RUN'; Style = 'AmberB' }) }
    if (Test-CfaLogEnabled) { $pills.Add(@{ Text = 'LOG'; Style = 'Accent' }) }

    return @($pills)
}

function Render-CfaMainMenu {
    param(
        [int]$SelectedIndex,
        [switch]$FullClear
    )

    $c    = $script:Theme
    $w    = Get-CfaUiWidth
    $sb   = [System.Text.StringBuilder]::new(2048)
    $vbar = [char]0x2502
    $ptr  = [char]0x25B8

    Build-CfaHeaderBlock -Sb $sb -Subtitle "Main Menu ($($script:TotalActions) actions)" -Width $w -Pills (Get-CfaHeaderPills)

    $nameWidth = 19
    $cntWidth  = 9
    $descWidth = [Math]::Max(18, $w - 39)

    for ($i = 0; $i -lt $Modules.Count; $i++) {
        $mod     = $Modules[$i]
        $isSel   = ($i -eq $SelectedIndex)
        $namePad = (Format-Truncate -Text $mod.Name -MaxLen $nameWidth).PadRight($nameWidth)
        $cntStr  = ("{0} actions" -f $mod.Items.Count).PadLeft($cntWidth)
        $descStr = (Format-Truncate -Text $mod.Description -MaxLen $descWidth).PadRight($descWidth)

        if ($isSel) {
            $line = " {0}{1}{2} [{3}] {4}{5} {6}{7}{8} {9}{10} {7}{11} {12}{13}" -f `
                $c.SelBg, $c.AccentB, $ptr, $mod.MenuKey, $c.Bright, $namePad, `
                $c.Norm, $c.Text, $cntStr, $c.Border, $vbar, $descStr, $c.Reset, $c.ClearLn
        }
        else {
            $line = "   {0}[{1}]{2} {3}{4}{2} {5}{6}{2} {7}{8}{2} {5}{9}{2} {10}" -f `
                $c.Accent, $mod.MenuKey, $c.Reset, $c.Text, $namePad, `
                $c.Muted, $cntStr, $c.Border, $vbar, $descStr, $c.ClearLn
        }
        [void]$sb.AppendLine($line)
    }

    $maxKey = $Modules[$Modules.Count - 1].MenuKey
    $dot    = [char]0x00B7
    $hint   = "$([char]0x2191)/$([char]0x2193) Move $dot Enter Open $dot 1-$maxKey Jump $dot / Search $dot D Dry-Run $dot L Log $dot Q Quit"
    Build-CfaFooterBlock -Sb $sb -HintPlain $hint -Width $w -Toast $script:StatusToast -ToastKind $script:StatusKind

    Write-CfaFrame -Sb $sb -FullClear:$FullClear
}

function Render-CfaCategoryMenu {
    param(
        [hashtable]$Module,
        [int]$SelectedIndex,
        [switch]$FullClear
    )

    $c   = $script:Theme
    $w   = Get-CfaUiWidth
    $sb  = [System.Text.StringBuilder]::new(2048)
    $ptr = [char]0x25B8

    Build-CfaHeaderBlock -Sb $sb -Subtitle $Module.Name -Width $w -Pills (Get-CfaHeaderPills)

    $idWidth    = 20
    $labelWidth = [Math]::Max(20, $w - 34)

    for ($i = 0; $i -lt $Module.Items.Count; $i++) {
        $item       = $Module.Items[$i]
        $isSel      = ($i -eq $SelectedIndex)
        $cleanLabel = ($item.Label -replace '\s*\(Admin\)\s*$', '').Trim()
        $labelPad   = (Format-Truncate -Text $cleanLabel -MaxLen $labelWidth).PadRight($labelWidth)
        $idPad      = (Format-Truncate -Text $item.Id -MaxLen $idWidth).PadLeft($idWidth)

        if ($isSel) {
            $badgeStyled = if ($item.RequiresAdmin) { "$($c.AmberB)ADMIN$($c.Norm)" } else { '     ' }
            $line = " {0}{1}{2} [{3}] {4}{5} {6} {7}{8}{9} {10}{11}" -f `
                $c.SelBg, $c.AccentB, $ptr, $item.MenuKey, $c.Bright, $labelPad, `
                $badgeStyled, $c.Norm, $c.Muted, $idPad, $c.Reset, $c.ClearLn
        }
        else {
            $badgeStyled = if ($item.RequiresAdmin) { "$($c.Amber)ADMIN$($c.Reset)" } else { '     ' }
            $line = "   {0}[{1}]{2} {3}{4}{2} {5} {6}{7}{2} {8}" -f `
                $c.Accent, $item.MenuKey, $c.Reset, $c.Text, $labelPad, `
                $badgeStyled, $c.Dim, $idPad, $c.ClearLn
        }
        [void]$sb.AppendLine($line)
    }

    $maxKey = $Module.Items[$Module.Items.Count - 1].MenuKey
    $dot    = [char]0x00B7
    $hint   = "$([char]0x2191)/$([char]0x2193) Move $dot Enter Run $dot 1-$maxKey Jump $dot / Search $dot B/Esc Back $dot D Dry-Run $dot Q Quit"
    Build-CfaFooterBlock -Sb $sb -HintPlain $hint -Width $w -Toast $script:StatusToast -ToastKind $script:StatusKind

    Write-CfaFrame -Sb $sb -FullClear:$FullClear
}

function Render-CfaSearchOverlay {
    param(
        [string]$Query,
        [array]$Matches,
        [int]$SelectedIndex,
        [switch]$FullClear
    )

    $c   = $script:Theme
    $w   = Get-CfaUiWidth
    $sb  = [System.Text.StringBuilder]::new(2048)
    $ptr = [char]0x25B8

    Build-CfaHeaderBlock -Sb $sb -Subtitle "Search ($($Matches.Count)/$($script:TotalActions))" -Width $w -Pills (Get-CfaHeaderPills)

    $queryDisp = Format-Truncate -Text $Query -MaxLen ($w - 22)
    [void]$sb.AppendLine(("  {0}/{1} {2}{3}{4}_{5}{6}" -f $c.AccentB, $c.Reset, $c.Bright, $queryDisp, $c.Accent, $c.Reset, $c.ClearLn))
    [void]$sb.AppendLine($c.ClearLn)

    $maxShow = 10
    if ($Matches.Count -eq 0) {
        [void]$sb.AppendLine(("   {0}No actions match '{1}'. Press Backspace to edit or Esc to return.{2}{3}" -f $c.Muted, $Query, $c.Reset, $c.ClearLn))
    }
    else {
        $start = 0
        if ($SelectedIndex -ge $maxShow) {
            $start = $SelectedIndex - $maxShow + 1
        }
        $end = [Math]::Min($Matches.Count - 1, $start + $maxShow - 1)

        $idWidth    = 20
        $labelWidth = [Math]::Max(20, $w - 30)

        for ($i = $start; $i -le $end; $i++) {
            $item       = $Matches[$i].Item
            $isSel      = ($i -eq $SelectedIndex)
            $cleanLabel = ($item.Label -replace '\s*\(Admin\)\s*$', '').Trim()
            $labelPad   = (Format-Truncate -Text $cleanLabel -MaxLen $labelWidth).PadRight($labelWidth)
            $idPad      = (Format-Truncate -Text $item.Id -MaxLen $idWidth).PadLeft($idWidth)

            if ($isSel) {
                $badgeStyled = if ($item.RequiresAdmin) { "$($c.AmberB)ADMIN$($c.Norm)" } else { '     ' }
                $line = " {0}{1}{2} {3}{4} {5} {6}{7}{8} {9}{10}" -f `
                    $c.SelBg, $c.AccentB, $ptr, $c.Bright, $labelPad, `
                    $badgeStyled, $c.Norm, $c.Muted, $idPad, $c.Reset, $c.ClearLn
            }
            else {
                $badgeStyled = if ($item.RequiresAdmin) { "$($c.Amber)ADMIN$($c.Reset)" } else { '     ' }
                $line = "   {0}{1}{2} {3} {4}{5}{2} {6}" -f `
                    $c.Text, $labelPad, $c.Reset, $badgeStyled, $c.Dim, $idPad, $c.ClearLn
            }
            [void]$sb.AppendLine($line)
        }

        if ($Matches.Count -gt $maxShow) {
            $showing = "{0}-{1} of {2}" -f ($start + 1), ($end + 1), $Matches.Count
            [void]$sb.AppendLine(("   {0}... showing {1} matches (keep typing or use arrows){2}{3}" -f $c.Dim, $showing, $c.Reset, $c.ClearLn))
        }
    }

    $dot  = [char]0x00B7
    $hint = "Type to filter  $dot  $([char]0x2191)/$([char]0x2193) Move  $dot  Enter Run  $dot  Backspace Delete  $dot  Esc Back"
    Build-CfaFooterBlock -Sb $sb -HintPlain $hint -Width $w -Toast $script:StatusToast -ToastKind $script:StatusKind

    Write-CfaFrame -Sb $sb -FullClear:$FullClear
}

function Invoke-CfaInteractiveAction {
    param([hashtable]$Item)

    $c = $script:Theme
    $cleanLabel = ($Item.Label -replace '\s*\(Admin\)\s*$', '').Trim()

    if ($script:CanReadKey) {
        try { [Console]::CursorVisible = $true } catch { }
    }

    Clear-CfaUiScreen
    $result = $null
    try {
        $actionId = $(if ($Item.ContainsKey('Action')) { $Item.Action } else { $Item.Id })

        # Keep the menu itself standard-user. Only actions marked ADMIN launch
        # an elevated dispatcher; dry-runs remain in this process.
        if ($Item.RequiresAdmin -and -not $script:DryRun -and -not (Test-CfaAdmin)) {
            Write-Host '  This action requires Administrator privileges.' -ForegroundColor Yellow
            $exitCode = Start-CfaElevatedDispatch -ActionId $actionId -Interactive
            if ($exitCode -eq 0) {
                Set-CfaUiStatus -Message ("Completed {0} (elevated)" -f $cleanLabel) -Kind 'ok'
            }
            else {
                Set-CfaUiStatus -Message ("{0} failed or elevation was cancelled" -f $cleanLabel) -Kind 'err'
            }
            return
        }

        $params = @{
            Action     = $actionId
            DryRun     = [bool]$script:DryRun
            NoPause    = $true
            Yes        = $false
            NoPrompt   = $false
            Path       = ''
            ConfigPath = $script:ConfigPath
            BaseDir    = $BaseDir
            Interactive = $true
        }
        if (Test-CfaLogEnabled) { $params.LogPath = Get-CfaLogPath }

        $result = & $Dispatcher @params

        Write-Host ''
        Write-Host ("  {0}Press any key to return to the menu...{1}" -f $c.Muted, $c.Reset) -NoNewline
        if ($script:CanReadKey) {
            $null = [Console]::ReadKey($true)
        }
        else {
            Read-Host | Out-Null
        }

        if ($null -ne $result) {
            Set-CfaUiStatus -Message $result.Toast -Kind $result.Kind
        }
        else {
            Set-CfaUiStatus -Message ("Completed {0}" -f $cleanLabel) -Kind 'ok'
        }
    }
    catch {
        Write-CfaLog -Level 'ERROR' -Message "Action '$($Item.Id)' threw: $($_.Exception.Message)"
        Write-Host ''
        Write-Host ("  {0}[ERROR] {1}{2}" -f $c.Red, $_.Exception.Message, $c.Reset)
        Write-Host ''
        Write-Host ("  {0}Press any key to return...{1}" -f $c.Muted, $c.Reset) -NoNewline
        if ($script:CanReadKey) {
            $null = [Console]::ReadKey($true)
        }
        else {
            Read-Host | Out-Null
        }
        Set-CfaUiStatus -Message ("Error in {0}: {1}" -f $Item.Id, $_.Exception.Message) -Kind 'err'
    }
    finally {
        $script:CfaStatus = Get-CfaStatusSafe
        if ($script:CanReadKey) {
            try { [Console]::CursorVisible = $false } catch { }
        }
    }
}

function Show-CfaSearchOverlay {
    $query = ''
    $idx   = 0
    $needsFullClear = $true

    if (-not $script:CanReadKey) {
        $q = (Read-Host '  Search keyword').Trim()
        Show-CfaCliSearch -Query $q
        return
    }

    while ($true) {
        $hits = @(Search-CfaCatalog -Query $query)
        if ($idx -ge $hits.Count) { $idx = [Math]::Max(0, $hits.Count - 1) }

        Render-CfaSearchOverlay -Query $query -Matches $hits -SelectedIndex $idx -FullClear:$needsFullClear
        $needsFullClear = $false

        $keyInfo = Read-CfaUiKey -OnResize {
            Render-CfaSearchOverlay -Query $query -Matches $hits -SelectedIndex $idx -FullClear
        }
        switch ($keyInfo.Key) {
            'Escape'    { return }
            'UpArrow'   { if ($hits.Count -gt 0) { $idx = ($idx - 1 + $hits.Count) % $hits.Count }; continue }
            'DownArrow' { if ($hits.Count -gt 0) { $idx = ($idx + 1) % $hits.Count }; continue }
            'Backspace' {
                if ($query.Length -gt 0) {
                    $query = $query.Substring(0, $query.Length - 1)
                    $idx = 0
                }
                continue
            }
            'Enter' {
                if ($hits.Count -gt 0) {
                    Invoke-CfaInteractiveAction -Item $hits[$idx].Item
                    $needsFullClear = $true
                }
                continue
            }
            default {
                $ch = $keyInfo.KeyChar
                if (-not [char]::IsControl($ch)) {
                    $query += $ch
                    $idx = 0
                }
            }
        }
    }
}

function Show-CfaCategoryMenu {
    param([hashtable]$Module)

    $idx = 0
    $needsFullClear = $true

    while ($true) {
        Render-CfaCategoryMenu -Module $Module -SelectedIndex $idx -FullClear:$needsFullClear
        $needsFullClear = $false

        if (-not $script:CanReadKey) {
            $choice = (Read-Host '  Select action (or /=Search, B=Back, D=Dry-Run, L=Log, Q=Quit)').Trim()
            if ($choice -match '^[qQ]$') { return 'quit' }
            if ($choice -match '^[bB]$' -or $choice -eq '') { return 'back' }
            if ($choice -eq '/') { Show-CfaSearchOverlay; $needsFullClear = $true; continue }
            if ($choice -match '^[dD]$') { Toggle-CfaLiveDryRun; continue }
            if ($choice -match '^[lL]$') { Toggle-CfaLiveLog; continue }
            $sel = $Module.Items | Where-Object { $_.MenuKey -ieq $choice } | Select-Object -First 1
            if ($sel) {
                Invoke-CfaInteractiveAction -Item $sel
                $needsFullClear = $true
            }
            else {
                Set-CfaUiStatus -Message "Unknown option: '$choice'" -Kind 'warn'
            }
            continue
        }

        $keyInfo = Read-CfaUiKey -OnResize {
            Render-CfaCategoryMenu -Module $Module -SelectedIndex $idx -FullClear
        }
        $script:StatusToast = ''

        switch ($keyInfo.Key) {
            'UpArrow'    { $idx = ($idx - 1 + $Module.Items.Count) % $Module.Items.Count; continue }
            'DownArrow'  { $idx = ($idx + 1) % $Module.Items.Count; continue }
            'Home'       { $idx = 0; continue }
            'End'        { $idx = $Module.Items.Count - 1; continue }
            'Escape'     { return 'back' }
            'Backspace'  { return 'back' }
            'LeftArrow'  { return 'back' }
            'Enter' {
                Invoke-CfaInteractiveAction -Item $Module.Items[$idx]
                $needsFullClear = $true
                continue
            }
            default {
                $ch = [string]$keyInfo.KeyChar
                if ($ch -eq 'k' -or $ch -eq 'K') { $idx = ($idx - 1 + $Module.Items.Count) % $Module.Items.Count; continue }
                if ($ch -eq 'j' -or $ch -eq 'J') { $idx = ($idx + 1) % $Module.Items.Count; continue }
                if ($ch -eq '/') { Show-CfaSearchOverlay; $needsFullClear = $true; continue }
                if ($ch -eq 'b' -or $ch -eq 'B') { return 'back' }
                if ($ch -eq 'q' -or $ch -eq 'Q') { return 'quit' }
                if ($ch -eq 'd' -or $ch -eq 'D') { Toggle-CfaLiveDryRun; continue }
                if ($ch -eq 'l' -or $ch -eq 'L') { Toggle-CfaLiveLog; continue }

                for ($m = 0; $m -lt $Module.Items.Count; $m++) {
                    if ($Module.Items[$m].MenuKey -ieq $ch) {
                        $idx = $m
                        Invoke-CfaInteractiveAction -Item $Module.Items[$m]
                        $needsFullClear = $true
                        break
                    }
                }
            }
        }
    }
}

try {
    if ($script:CanReadKey) {
        try {
            [Console]::Title = 'CFA Exclusion Manager'
            [Console]::CursorVisible = $false
        }
        catch { }
    }

    $mainIdx = 0
    $needsFullClear = $true

    :mainLoop while ($true) {
        Render-CfaMainMenu -SelectedIndex $mainIdx -FullClear:$needsFullClear
        $needsFullClear = $false

        if (-not $script:CanReadKey) {
            $inputChoice = (Read-Host '  Select module (or /=Search, D=Dry-Run, L=Log, Q=Quit)').Trim()
            if ($inputChoice -match '^[qQ]$' -or $inputChoice -eq '') { break mainLoop }
            if ($inputChoice -eq '/') { Show-CfaSearchOverlay; $needsFullClear = $true; continue }
            if ($inputChoice -match '^[dD]$') { Toggle-CfaLiveDryRun; continue }
            if ($inputChoice -match '^[lL]$') { Toggle-CfaLiveLog; continue }
            $chosenMod = $Modules | Where-Object { $_.MenuKey -ieq $inputChoice } | Select-Object -First 1
            if ($chosenMod) {
                $res = Show-CfaCategoryMenu -Module $chosenMod
                if ($res -eq 'quit') { break mainLoop }
                $needsFullClear = $true
            }
            else {
                Set-CfaUiStatus -Message "Unknown module: '$inputChoice'" -Kind 'warn'
            }
            continue
        }

        $keyInfo = Read-CfaUiKey -OnResize {
            Render-CfaMainMenu -SelectedIndex $mainIdx -FullClear
        }
        $script:StatusToast = ''

        switch ($keyInfo.Key) {
            'UpArrow'   { $mainIdx = ($mainIdx - 1 + $Modules.Count) % $Modules.Count; continue }
            'DownArrow' { $mainIdx = ($mainIdx + 1) % $Modules.Count; continue }
            'Home'      { $mainIdx = 0; continue }
            'End'       { $mainIdx = $Modules.Count - 1; continue }
            'Escape'    { break mainLoop }
            'Enter' {
                $res = Show-CfaCategoryMenu -Module $Modules[$mainIdx]
                if ($res -eq 'quit') { break mainLoop }
                $needsFullClear = $true
                continue
            }
            'RightArrow' {
                $res = Show-CfaCategoryMenu -Module $Modules[$mainIdx]
                if ($res -eq 'quit') { break mainLoop }
                $needsFullClear = $true
                continue
            }
            default {
                $ch = [string]$keyInfo.KeyChar
                if ($ch -eq 'k' -or $ch -eq 'K') { $mainIdx = ($mainIdx - 1 + $Modules.Count) % $Modules.Count; continue }
                if ($ch -eq 'j' -or $ch -eq 'J') { $mainIdx = ($mainIdx + 1) % $Modules.Count; continue }
                if ($ch -eq '/') { Show-CfaSearchOverlay; $needsFullClear = $true; continue }
                if ($ch -eq 'q' -or $ch -eq 'Q') { break mainLoop }
                if ($ch -eq 'd' -or $ch -eq 'D') { Toggle-CfaLiveDryRun; continue }
                if ($ch -eq 'l' -or $ch -eq 'L') { Toggle-CfaLiveLog; continue }

                for ($m = 0; $m -lt $Modules.Count; $m++) {
                    if ($Modules[$m].MenuKey -ieq $ch) {
                        $mainIdx = $m
                        $res = Show-CfaCategoryMenu -Module $Modules[$m]
                        if ($res -eq 'quit') { break mainLoop }
                        $needsFullClear = $true
                        break
                    }
                }
            }
        }
    }
}
finally {
    if ($script:CanReadKey) {
        try {
            [Console]::CursorVisible = $true
            [Console]::WriteLine('')
        }
        catch { }
    }
    Close-CfaLogger -ExitCode 0
}
