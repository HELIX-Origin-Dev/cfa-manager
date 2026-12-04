<#
.SYNOPSIS
    Hardened INI configuration parser for CFA Exclusion Manager.
.DESCRIPTION
    Parses config.ini into a strongly-shaped PSCustomObject with validated
    integers, booleans, comma-separated lists, and regular expressions. Invalid
    values fall back to safe defaults and are reported through Config.Warnings
    instead of aborting the session.
#>

function Get-CfaConfig {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ConfigPath
    )

    $defaults = [ordered]@{
        DryRun                = $false
        EnableLogging         = $true
        LogRetentionDays      = 14
        ScanDepth             = 3
        RelativePaths         = @('Program Files', 'Program Files (x86)', 'Games', 'Apps', 'Tools', 'Portable')
        ScanUserLocalPrograms = $true
        SkipFolderPattern     = '\\(Windows Defender|Windows Media Player|Windows Mail|Windows Photo Viewer|Internet Explorer|Common Files|McAfeePre)\\'
        IgnoreBinaryPattern   = '(unins\d*|uninstall|setup|install|update|updater|crash|helper|redist|vcredist|dxsetup|elevate|service|daemon)\.exe$'
        CustomAllowNames      = @('7zFM.exe', '7z.exe', 'ShareX.exe', 'obs64.exe', 'Notepad++.exe', 'qbittorrent.exe')
        BackupRetentionDays   = 30
        VerifyBackupChecksums = $true
        DiffPreviewLimit      = 20
        ScheduleTaskName      = ''
        ScheduleFrequency     = ''
        ScheduleTime          = ''
        ScheduleDaysOfWeek    = @()
    }

    $config = [ordered]@{}
    foreach ($key in $defaults.Keys) {
        $config[$key] = $defaults[$key]
    }

    $warnings = [System.Collections.Generic.List[string]]::new()

    if (-not (Test-Path -LiteralPath $ConfigPath -PathType Leaf)) {
        $warnings.Add("Config file not found at '$ConfigPath'; using built-in defaults.")
        $config['Warnings']   = @($warnings)
        $config['ConfigPath'] = $ConfigPath
        return [PSCustomObject]$config
    }

    $lineNo = 0
    foreach ($rawLine in Get-Content -LiteralPath $ConfigPath -Encoding UTF8) {
        $lineNo++
        $line = $rawLine.Trim()

        if ([string]::IsNullOrWhiteSpace($line) -or
            $line.StartsWith(';') -or
            $line.StartsWith('#') -or
            ($line.StartsWith('[') -and $line.EndsWith(']'))) {
            continue
        }

        $eq = $line.IndexOf('=')
        if ($eq -lt 1) {
            $warnings.Add("Line ${lineNo}: ignored malformed entry (expected key=value).")
            continue
        }

        $key = $line.Substring(0, $eq).Trim()
        $val = $line.Substring($eq + 1).Trim()

        switch ($key) {
            'DryRun'                { $config['DryRun'] = ($val -match '^(true|1|yes|on)$') }
            'EnableLogging'         { $config['EnableLogging'] = ($val -match '^(true|1|yes|on)$') }
            'LogRetentionDays'      { $config['LogRetentionDays'] = Get-CfaBoundedInt -Value $val -Default 14 -Min 0 -Max 365 -Line $lineNo -Name 'LogRetentionDays' -Warnings $warnings }
            'ScanDepth'             { $config['ScanDepth'] = Get-CfaBoundedInt -Value $val -Default 3 -Min 0 -Max 10 -Line $lineNo -Name 'ScanDepth' -Warnings $warnings }
            'RelativePaths'         { $config['RelativePaths'] = @($val -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
            'ScanUserLocalPrograms' { $config['ScanUserLocalPrograms'] = ($val -match '^(true|1|yes|on)$') }
            'SkipFolderPattern'     { if (Test-CfaRegexPattern -Pattern $val) { $config['SkipFolderPattern'] = $val } else { $warnings.Add("Line ${lineNo}: invalid SkipFolderPattern regex; keeping default.") } }
            'IgnoreBinaryPattern'   { if (Test-CfaRegexPattern -Pattern $val) { $config['IgnoreBinaryPattern'] = $val } else { $warnings.Add("Line ${lineNo}: invalid IgnoreBinaryPattern regex; keeping default.") } }
            'CustomAllowNames'      { $config['CustomAllowNames'] = @($val -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ }) }
            'BackupRetentionDays'   { $config['BackupRetentionDays'] = Get-CfaBoundedInt -Value $val -Default 30 -Min 0 -Max 3650 -Line $lineNo -Name 'BackupRetentionDays' -Warnings $warnings }
            'VerifyBackupChecksums' { if (-not [string]::IsNullOrWhiteSpace($val)) { $config['VerifyBackupChecksums'] = ($val -match '^(true|1|yes|on)$') } }
            'DiffPreviewLimit'      { if (-not [string]::IsNullOrWhiteSpace($val)) { $config['DiffPreviewLimit'] = Get-CfaBoundedInt -Value $val -Default 20 -Min 0 -Max 200 -Line $lineNo -Name 'DiffPreviewLimit' -Warnings $warnings } }
            'ScheduleTaskName' {
                $name = $val.Trim()
                if ([string]::IsNullOrWhiteSpace($name)) {
                    $config['ScheduleTaskName'] = ''
                }
                elseif ($name.Length -gt 200) {
                    $warnings.Add("Line ${lineNo}: ScheduleTaskName must be 1-200 characters; leaving unset.")
                }
                else {
                    $config['ScheduleTaskName'] = $name
                }
            }
            'ScheduleFrequency' {
                $freq = $val.Trim().ToLowerInvariant()
                if ([string]::IsNullOrWhiteSpace($freq)) {
                    $config['ScheduleFrequency'] = ''
                }
                elseif ($freq -eq 'daily' -or $freq -eq 'weekly') {
                    $config['ScheduleFrequency'] = (Get-Culture).TextInfo.ToTitleCase($freq)
                }
                else {
                    $warnings.Add("Line ${lineNo}: ScheduleFrequency must be Daily or Weekly; leaving unset.")
                }
            }
            'ScheduleTime' {
                if ([string]::IsNullOrWhiteSpace($val)) {
                    $config['ScheduleTime'] = ''
                }
                elseif ($val -match '^([01]\d|2[0-3]):[0-5]\d$') {
                    $config['ScheduleTime'] = $val
                }
                else {
                    $warnings.Add("Line ${lineNo}: ScheduleTime must use 24-hour HH:mm (for example 03:00); leaving unset.")
                }
            }
            'ScheduleDaysOfWeek' {
                $days = [System.Collections.Generic.List[string]]::new()
                $bad  = [System.Collections.Generic.List[string]]::new()
                foreach ($day in ($val -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ })) {
                    try {
                        $parsed = [System.DayOfWeek]$day
                        if (-not $days.Contains($parsed.ToString())) { $days.Add($parsed.ToString()) }
                    }
                    catch {
                        $bad.Add($day)
                    }
                }
                if ($bad.Count -gt 0) {
                    $warnings.Add("Line ${lineNo}: ScheduleDaysOfWeek contains an invalid day; leaving unset.")
                }
                else {
                    $config['ScheduleDaysOfWeek'] = @($days)
                }
            }
            default                 { $warnings.Add("Line ${lineNo}: unknown key '$key' ignored.") }
        }
    }

    if ($config['RelativePaths'].Count -eq 0) {
        $config['RelativePaths'] = @($defaults['RelativePaths'])
        $warnings.Add('RelativePaths was empty; restored default scan roots.')
    }

    $config['Warnings']   = @($warnings)
    $config['ConfigPath'] = $ConfigPath
    return [PSCustomObject]$config
}

function Get-CfaBoundedInt {
    [CmdletBinding()]
    param(
        [string]$Value,
        [int]$Default,
        [int]$Min,
        [int]$Max,
        [int]$Line,
        [string]$Name,
        [System.Collections.Generic.List[string]]$Warnings
    )

    $parsed = 0
    if (-not [int]::TryParse($Value, [ref]$parsed)) {
        if ($null -ne $Warnings) { $Warnings.Add("Line ${Line}: $Name must be an integer; using $Default.") }
        return $Default
    }

    if ($parsed -lt $Min -or $parsed -gt $Max) {
        $clamped = [Math]::Max($Min, [Math]::Min($Max, $parsed))
        if ($null -ne $Warnings) { $Warnings.Add("Line ${Line}: $Name=$parsed is out of range ($Min-$Max); clamped to $clamped.") }
        return $clamped
    }

    return $parsed
}

function Test-CfaRegexPattern {
    [CmdletBinding()]
    param([string]$Pattern)

    if ([string]::IsNullOrWhiteSpace($Pattern)) {
        return $false
    }

    try {
        $null = [regex]::new($Pattern)
        return $true
    }
    catch {
        return $false
    }
}
