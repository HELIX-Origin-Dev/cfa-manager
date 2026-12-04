<#
.SYNOPSIS
    Pester 5 unit and integration tests for CFA Exclusion Manager.
.DESCRIPTION
    All tests are dry-run safe and never mutate Windows Defender preferences.
    CLI and dispatcher tests execute in child PowerShell 7 processes where needed.
#>

BeforeAll {
    # Resolve paths at run time. Assigning these at file scope only runs during
    # discovery, so Pester's execution scope never sees the values.
    $script:RepoRoot = Split-Path -Path $PSScriptRoot -Parent
    $script:Scripts  = Join-Path $script:RepoRoot 'scripts'
    $script:Menu     = Join-Path $script:Scripts 'menu.ps1'
    $script:Dispatcher = Join-Path $script:Scripts 'ps\cfa.ps1'
    $script:Pwsh     = (Get-Process -Id $PID).Path

    function Invoke-CfaMenuCli {
        param([string[]]$Arguments)

        $previousNoColor = $env:NO_COLOR
        $env:NO_COLOR = '1'
        try {
            $output = & $script:Pwsh -NoProfile -ExecutionPolicy Bypass -File $script:Menu -BaseDir $script:RepoRoot @Arguments 2>&1
            return [PSCustomObject]@{
                Output   = ($output | Out-String)
                ExitCode = $LASTEXITCODE
            }
        }
        finally {
            if ($null -eq $previousNoColor) {
                Remove-Item Env:\NO_COLOR -ErrorAction SilentlyContinue
            }
            else {
                $env:NO_COLOR = $previousNoColor
            }
        }
    }
}

Describe 'Repository structure and encoding' {
    It 'contains all required runtime entry files' {
        Test-Path -LiteralPath (Join-Path $script:RepoRoot 'CFAManager.bat') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:RepoRoot 'README.txt') | Should -BeTrue
        Test-Path -LiteralPath (Join-Path $script:RepoRoot 'config.ini') | Should -BeTrue
        Test-Path -LiteralPath $script:Menu | Should -BeTrue
        Test-Path -LiteralPath $script:Dispatcher | Should -BeTrue
    }

    It 'starts the TUI as a standard user and elevates only per action' {
        $bat = Get-Content -LiteralPath (Join-Path $script:RepoRoot 'CFAManager.bat') -Raw
        $menuText = Get-Content -LiteralPath $script:Menu -Raw

        $bat | Should -Not -Match 'Start-Process[^\r\n]*-Verb RunAs'
        $menuText | Should -Match 'Start-CfaElevatedDispatch -ActionId \$actionId -Interactive'
        $menuText | Should -Not -Match 'CFA management requires Administrator privileges\. Requesting UAC elevation'
    }

    It 'uses CRLF line endings for .bat, .ps1, and .txt files' {
        $targets = Get-ChildItem -Path $script:RepoRoot -Recurse -File -Include '*.bat', '*.ps1', '*.txt' |
            Where-Object { $_.FullName -notmatch '[\\/](\.git|book|logs|backups)[\\/]' }

        $violations = [System.Collections.Generic.List[string]]::new()
        foreach ($file in $targets) {
            $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
            for ($i = 0; $i -lt $bytes.Length - 1; $i++) {
                if ($bytes[$i] -eq 10 -and $bytes[$i - 1] -ne 13) {
                    $violations.Add($file.FullName)
                    break
                }
            }
        }

        $violations | Should -BeNullOrEmpty
    }

    It 'uses LF line endings for Markdown files' {
        $targets = Get-ChildItem -Path $script:RepoRoot -Recurse -File -Filter '*.md' |
            Where-Object { $_.FullName -notmatch '[\\/](\.git|book|logs|backups)[\\/]' }

        $violations = [System.Collections.Generic.List[string]]::new()
        foreach ($file in $targets) {
            $bytes = [System.IO.File]::ReadAllBytes($file.FullName)
            for ($i = 1; $i -lt $bytes.Length; $i++) {
                if ($bytes[$i] -eq 10 -and $bytes[$i - 1] -eq 13) {
                    $violations.Add($file.FullName)
                    break
                }
            }
        }

        $violations | Should -BeNullOrEmpty
    }
}

Describe 'PowerShell 7 syntax' {
    It 'parses every .ps1 file under scripts\ and tests\' {
        $files = Get-ChildItem -Path $script:Scripts, (Join-Path $script:RepoRoot 'tests') -Recurse -File -Filter '*.ps1'
        $failures = [System.Collections.Generic.List[string]]::new()

        foreach ($file in $files) {
            $tokens = $null
            $errors = $null
            $null = [System.Management.Automation.Language.Parser]::ParseFile($file.FullName, [ref]$tokens, [ref]$errors)
            if ($errors.Count -gt 0) {
                $failures.Add(("{0}: {1}" -f $file.FullName, ($errors[0].Message)))
            }
        }

        $failures | Should -BeNullOrEmpty
    }
}

Describe 'Catalog integrity' {
    BeforeAll {
        . (Join-Path $script:Scripts 'catalog.ps1')
        $script:Catalog = Get-CfaCatalog
    }

    It 'defines five built-in modules' {
        $script:Catalog.Count | Should -Be 5
    }

    It 'defines fifteen built-in actions with unique IDs' {
        $ids = @($script:Catalog | ForEach-Object { $_.Items } | ForEach-Object { $_.Id })
        $ids.Count | Should -Be 15
        ($ids | Select-Object -Unique).Count | Should -Be $ids.Count
    }

    It 'marks every Defender-mutating action as requiring admin' {
        $adminIds = @(
            'smart-scan', 'scan-path', 'add-app', 'list-apps',
            'remove-app', 'clear-apps', 'export-backup', 'import-backup', 'cfa-status',
            'schedule-install', 'schedule-remove'
        )
        foreach ($module in $script:Catalog) {
            foreach ($item in $module.Items) {
                if ($adminIds -contains $item.Id) {
                    $item.RequiresAdmin | Should -BeTrue -Because "$($item.Id) reads or writes Defender preferences or scheduled tasks"
                }
            }
        }
    }

    It 'keeps diagnostic and status actions standard-user friendly' {
        $std = @($script:Catalog | ForEach-Object { $_.Items } | Where-Object { -not $_.RequiresAdmin } | ForEach-Object { $_.Id })
        $std | Should -Contain 'config-info'
        $std | Should -Contain 'log-info'
        $std | Should -Contain 'policy-report'
        $std | Should -Contain 'schedule-status'
    }

    It 'finds actions by ID and searches labels' {
        (Find-CfaAction -ActionId 'smart-scan').Id | Should -Be 'smart-scan'
        @(Search-CfaCatalog -Query 'backup').Count | Should -BeGreaterThan 0
        @(Search-CfaCatalog -Query 'definitely-no-such-action-xyz').Count | Should -Be 0
    }
}

Describe 'Configuration parser' {
    BeforeAll {
        . (Join-Path $script:Scripts 'config.ps1')
        $script:RealConfig = Get-CfaConfig -ConfigPath (Join-Path $script:RepoRoot 'config.ini')
    }

    It 'loads the shipped config.ini without warnings' {
        $script:RealConfig.Warnings.Count | Should -Be 0
        $script:RealConfig.ScanDepth | Should -Be 3
        $script:RealConfig.LogRetentionDays | Should -Be 14
        $script:RealConfig.BackupRetentionDays | Should -Be 30
        $script:RealConfig.EnableLogging | Should -BeTrue
        $script:RealConfig.VerifyBackupChecksums | Should -BeTrue
        $script:RealConfig.DiffPreviewLimit | Should -Be 20
    }

    It 'leaves blank automation settings unset for runtime prompting' {
        $script:RealConfig.ScheduleTaskName | Should -Be ''
        $script:RealConfig.ScheduleFrequency | Should -Be ''
        $script:RealConfig.ScheduleTime | Should -Be ''
        @($script:RealConfig.ScheduleDaysOfWeek).Count | Should -Be 0
    }

    It 'accepts explicit automation settings and rejects invalid ones' {
        $ini = Join-Path $TestDrive 'automation.ini'
        @(
            '[Automation]',
            'ScheduleTaskName=Nightly Allowlist',
            'ScheduleFrequency=Weekly',
            'ScheduleTime=04:15',
            'ScheduleDaysOfWeek=Monday,Wednesday'
        ) | Set-Content -LiteralPath $ini -Encoding UTF8
        $config = Get-CfaConfig -ConfigPath $ini
        $config.Warnings.Count | Should -Be 0
        $config.ScheduleTaskName | Should -Be 'Nightly Allowlist'
        $config.ScheduleFrequency | Should -Be 'Weekly'
        $config.ScheduleTime | Should -Be '04:15'
        @($config.ScheduleDaysOfWeek) | Should -Be @('Monday', 'Wednesday')

        @(
            '[Automation]',
            'ScheduleFrequency=Sometimes',
            'ScheduleTime=25:99',
            'ScheduleDaysOfWeek=Funday'
        ) | Set-Content -LiteralPath $ini -Encoding UTF8
        $bad = Get-CfaConfig -ConfigPath $ini
        $bad.Warnings.Count | Should -Be 3
        $bad.ScheduleFrequency | Should -Be ''
        $bad.ScheduleTime | Should -Be ''
        @($bad.ScheduleDaysOfWeek).Count | Should -Be 0
    }

    It 'falls back to defaults when the file is missing' {
        $config = Get-CfaConfig -ConfigPath (Join-Path $TestDrive 'missing.ini')
        $config.ScanDepth | Should -Be 3
        $config.Warnings.Count | Should -BeGreaterThan 0
    }

    It 'clamps out-of-range integers and reports warnings' {
        $ini = Join-Path $TestDrive 'clamp.ini'
        @('[General]', 'ScanDepth=99', 'LogRetentionDays=-5') | Set-Content -LiteralPath $ini -Encoding UTF8
        $config = Get-CfaConfig -ConfigPath $ini
        $config.ScanDepth | Should -Be 10
        $config.LogRetentionDays | Should -Be 0
        $config.Warnings.Count | Should -Be 2
    }

    It 'rejects invalid regular expressions and keeps defaults' {
        $ini = Join-Path $TestDrive 'regex.ini'
        @('[Scanning]', 'SkipFolderPattern=([unclosed') | Set-Content -LiteralPath $ini -Encoding UTF8
        $config = Get-CfaConfig -ConfigPath $ini
        $config.SkipFolderPattern | Should -Be '\\(Windows Defender|Windows Media Player|Windows Mail|Windows Photo Viewer|Internet Explorer|Common Files|McAfeePre)\\'
        $config.Warnings.Count | Should -BeGreaterThan 0
    }
}

Describe 'Logger' {
    It 'writes SESSION START/END and INSERT entries with RETENTION-safe custom path' {
        . (Join-Path $script:Scripts 'logger.ps1')
        $path = Join-Path $TestDrive 'cfa-manager-test.log'
        $logPath = Initialize-CfaLogger -BaseDir $TestDrive -CustomLogPath $path -RetentionDays 7
        $logPath | Should -Be $path
        Write-CfaLog -Level 'ADD' -Message 'Added C:\Tools\sample.exe'
        Close-CfaLogger -ExitCode 0
        Test-CfaLogEnabled | Should -BeFalse

        $text = Get-Content -LiteralPath $path -Raw
        $text | Should -Match 'SESSION START'
        $text | Should -Match 'SESSION END \| ExitCode=0'
        $text | Should -Match '\[ADD\] Added C:\\Tools\\sample.exe'
    }
}

Describe 'CFA status normalization' {
    BeforeAll {
        . (Join-Path $script:Scripts 'cfa_core.ps1')
    }

    It 'filters Defender N/A placeholders and marks the allowlist unreadable' {
        Mock Get-MpPreference {
            [PSCustomObject]@{
                EnableControlledFolderAccess = 1
                ControlledFolderAccessAllowedApplications = @(
                    'N/A: Must be an administrator to view exclusions',
                    'C:\Tools\sample.exe'
                )
                ControlledFolderAccessProtectedFolders = @('N/A: Must be an administrator to view exclusions')
            }
        }

        $status = Get-CfaStatus
        @($status.AllowedApps) | Should -Be @('C:\Tools\sample.exe')
        @($status.ProtectedFolders).Count | Should -Be 0
        $status.AllowlistReadable | Should -BeFalse
        $status.ProtectedFoldersReadable | Should -BeFalse
    }
}

Describe 'Backup integrity and import diff' {
    BeforeAll {
        . (Join-Path $script:Scripts 'cfa_core.ps1')
    }

    It 'writes and verifies a SHA-256 manifest' {
        $backup = Join-Path $TestDrive 'cfa_backup_test.json'
        Set-Content -LiteralPath $backup -Value '{"AllowedApps":["C:\\Tools\\a.exe"]}' -Encoding UTF8
        $manifest = Write-CfaBackupManifest -BackupPath $backup

        Test-Path -LiteralPath $manifest | Should -BeTrue
        $result = Test-CfaBackupManifest -BackupPath $backup
        $result.Status | Should -Be 'valid'
    }

    It 'detects a modified snapshot' {
        $backup = Join-Path $TestDrive 'cfa_backup_tampered.json'
        Set-Content -LiteralPath $backup -Value '{"AllowedApps":["C:\\Tools\\a.exe"]}' -Encoding UTF8
        $null = Write-CfaBackupManifest -BackupPath $backup
        Add-Content -LiteralPath $backup -Value ' ' -Encoding UTF8

        (Test-CfaBackupManifest -BackupPath $backup).Status | Should -Be 'mismatch'
    }

    It 'reports a missing manifest without blocking the caller' {
        $backup = Join-Path $TestDrive 'cfa_backup_nomanifest.json'
        Set-Content -LiteralPath $backup -Value '{}' -Encoding UTF8
        (Test-CfaBackupManifest -BackupPath $backup).Status | Should -Be 'missing'
    }

    It 'computes add, unchanged, and retained entries case-insensitively' {
        $diff = Get-CfaImportDiff -Current @('C:\Tools\a.exe', 'C:\Tools\b.exe') `
            -Incoming @('c:\tools\B.EXE', 'C:\Tools\c.exe')

        @($diff.Add) | Should -Be @('C:\Tools\c.exe')
        @($diff.Unchanged) | Should -Be @('c:\tools\B.EXE')
        @($diff.Retained) | Should -Be @('C:\Tools\a.exe')
        $diff.CurrentCount | Should -Be 2
        $diff.IncomingCount | Should -Be 2
    }
}

Describe 'Automation planning' {
    BeforeAll {
        . (Join-Path $script:Scripts 'cfa_core.ps1')
        . (Join-Path $script:Scripts 'config.ps1')
        $script:AutoConfig = Get-CfaConfig -ConfigPath (Join-Path $script:RepoRoot 'config.ini')
    }

    It 'uses documented fallbacks when automation settings are blank' {
        $plan = Get-CfaSchedulePlan -Config $script:AutoConfig -BaseDir $script:RepoRoot
        $plan.TaskName | Should -Be 'CFA Exclusion Manager Auto-Allow'
        $plan.Frequency | Should -Be 'Daily'
        $plan.Time | Should -Be '03:00'
        ($plan.DaysOfWeek -join ',') | Should -Be 'Sunday'
        $plan.Sources.Values | ForEach-Object { $_ | Should -Be 'default' }
    }

    It 'accepts CLI argument overrides' {
        $plan = Get-CfaSchedulePlan -Config $script:AutoConfig -BaseDir $script:RepoRoot `
            -TaskName 'Nightly Allowlist' -Frequency 'weekly' -Time '04:15' -DaysOfWeek 'Monday,Wednesday'
        $plan.TaskName | Should -Be 'Nightly Allowlist'
        $plan.Frequency | Should -Be 'Weekly'
        $plan.Time | Should -Be '04:15'
        ($plan.DaysOfWeek -join ',') | Should -Be 'Monday,Wednesday'
        $plan.Sources.TaskName | Should -Be 'argument'
    }

    It 'rejects invalid frequency, time, and day overrides' {
        { Get-CfaSchedulePlan -Config $script:AutoConfig -BaseDir $script:RepoRoot -Frequency 'Sometimes' } | Should -Throw
        { Get-CfaSchedulePlan -Config $script:AutoConfig -BaseDir $script:RepoRoot -Time '25:99' } | Should -Throw
        { Get-CfaSchedulePlan -Config $script:AutoConfig -BaseDir $script:RepoRoot -DaysOfWeek 'Funday' } | Should -Throw
    }
}

Describe 'TUI helpers' {
    BeforeAll {
        . (Join-Path $script:Scripts 'tui.ps1')
    }

    It 'truncates long strings with an ellipsis' {
        (Format-Truncate -Text 'abcdefghij' -MaxLen 5).Length | Should -Be 5
        (Format-Truncate -Text 'abc' -MaxLen 5) | Should -Be 'abc'
        (Format-Truncate -Text 'abc' -MaxLen 0) | Should -Be ''
    }

    It 'returns a bounded UI width' {
        $width = Get-CfaUiWidth
        $width | Should -BeGreaterOrEqual 68
        $width | Should -BeLessOrEqual 84
    }

    It 'returns a palette value without throwing' {
        # Values are empty when output is redirected or NO_COLOR is set, so only
        # assert that the lookup resolves to a string rather than $null.
        (Get-CfaThemeColor -Style 'Accent') | Should -Not -Be $null
        (Get-CfaThemeColor -Style 'DoesNotExist') | Should -Not -Be $null
    }
}

Describe 'CLI surfaces' {
    It 'lists all modules and action IDs' {
        $result = Invoke-CfaMenuCli -Arguments @('--list')
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match '5 modules, 15 actions'
        $result.Output | Should -Match 'smart-scan'
        $result.Output | Should -Match 'export-backup'
        $result.Output | Should -Match 'schedule-install'
        $result.Output | Should -Match 'policy-report'
    }

    It 'searches actions by keyword' {
        $result = Invoke-CfaMenuCli -Arguments @('--search', 'backup')
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match 'export-backup'
        $result.Output | Should -Match 'import-backup'

        $schedule = Invoke-CfaMenuCli -Arguments @('--search', 'schedule')
        $schedule.ExitCode | Should -Be 0
        $schedule.Output | Should -Match 'schedule-install'
    }

    It 'prints usage with --help' {
        $result = Invoke-CfaMenuCli -Arguments @('--help')
        $result.ExitCode | Should -Be 0
        $result.Output | Should -Match 'USAGE'
        $result.Output | Should -Match '--dry-run'
        $result.Output | Should -Match '--frequency'
        $result.Output | Should -Match '--diff-limit'
    }

    It 'rejects invalid schedule arguments with exit code 2' {
        $badTime = Invoke-CfaMenuCli -Arguments @('--schedule-install', '--time', '25:99')
        $badTime.ExitCode | Should -Be 2
        $badTime.Output | Should -Match 'Invalid time'

        $badDay = Invoke-CfaMenuCli -Arguments @('--schedule-install', '--days', 'Funday')
        $badDay.ExitCode | Should -Be 2
        $badDay.Output | Should -Match 'Invalid day'
    }

    It 'rejects unknown action IDs with exit code 2' {
        $result = Invoke-CfaMenuCli -Arguments @('--run', 'not-a-real-action', '--no-pause')
        $result.ExitCode | Should -Be 2
        $result.Output | Should -Match "Unknown action ID"
    }
}

Describe 'Safe dispatcher execution' {
    It 'returns a structured config-info result' {
        $result = & $script:Dispatcher -Action 'config-info' -NoPause -BaseDir $script:RepoRoot `
            -ConfigPath (Join-Path $script:RepoRoot 'config.ini')
        $result.Action | Should -Be 'config-info'
        $result.Kind | Should -BeIn @('ok', 'warn')
        $result.Toast | Should -Not -BeNullOrEmpty
    }

    It 'dry-runs a scan path without mutating Defender' {
        $dir = Join-Path $TestDrive 'scan-target'
        New-Item -ItemType Directory -Path $dir -Force | Out-Null
        $fake = Join-Path $dir 'sample.exe'
        Set-Content -LiteralPath $fake -Value 'not a real executable' -Encoding ASCII

        $result = & $script:Dispatcher -Action 'scan-path' -Path $dir -DryRun -NoPause -BaseDir $script:RepoRoot `
            -ConfigPath (Join-Path $script:RepoRoot 'config.ini')
        $result.Action | Should -Be 'scan-path'
        $result.DryRun | Should -BeTrue
        $result.Kind | Should -BeIn @('ok', 'warn', 'info')
    }

    It 'dry-runs clear-apps without requiring elevation' {
        $result = & $script:Dispatcher -Action 'clear-apps' -DryRun -NoPause -BaseDir $script:RepoRoot `
            -ConfigPath (Join-Path $script:RepoRoot 'config.ini')
        $result.Action | Should -Be 'clear-apps'
        $result.DryRun | Should -BeTrue
        $result.Kind | Should -BeIn @('ok', 'warn', 'info')
    }

    It 'dry-runs schedule-install with CLI schedule overrides' {
        $result = & $script:Dispatcher -Action 'schedule-install' -DryRun -NoPause -BaseDir $script:RepoRoot `
            -ConfigPath (Join-Path $script:RepoRoot 'config.ini') `
            -ScheduleFrequency 'Weekly' -ScheduleTime '04:15' -ScheduleDaysOfWeek 'Monday,Wednesday' `
            -ScheduleTaskName 'CFA Test Task'
        $result.Action | Should -Be 'schedule-install'
        $result.DryRun | Should -BeTrue
        $result.Kind | Should -BeIn @('warn', 'err')
    }

    It 'reports schedule status without registering a task' {
        $result = & $script:Dispatcher -Action 'schedule-status' -NoPause -BaseDir $script:RepoRoot `
            -ConfigPath (Join-Path $script:RepoRoot 'config.ini')
        $result.Action | Should -Be 'schedule-status'
        $result.Kind | Should -BeIn @('ok', 'warn', 'err')
    }

    It 'returns a structured policy report' {
        $result = & $script:Dispatcher -Action 'policy-report' -NoPause -BaseDir $script:RepoRoot `
            -ConfigPath (Join-Path $script:RepoRoot 'config.ini')
        $result.Action | Should -Be 'policy-report'
        $result.Kind | Should -BeIn @('ok', 'warn', 'err')
        $result.Toast | Should -Not -BeNullOrEmpty
    }
}
