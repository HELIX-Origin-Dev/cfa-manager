<#
.SYNOPSIS
    Single source of truth for all CFA Exclusion Manager modules and actions.
.DESCRIPTION
    Defines every CFA action ID, interactive menu hotkey, and elevation flag.
    Automatically discovers drop-in pluggable modules under scripts\modules\*.ps1
    (ignoring _*.ps1 and *.disabled.ps1) using the same contract as the
    HELIX-Origin-Dev Windows Utilities Menu.
#>

function Get-CfaCatalog {
    [CmdletBinding()]
    param(
        [string]$ModulesDir = (Join-Path $PSScriptRoot 'modules')
    )

    $modules   = [System.Collections.Generic.List[hashtable]]::new()
    $builtIn = @(
        @{
            MenuKey     = '1'
            ModuleId    = 'scan'
            Name        = 'Scan & Allow'
            Description = 'Smart scan, folder scan, manual add'
            Optional    = $false
            Items       = @(
                @{ Id = 'smart-scan'; MenuKey = '1'; Label = 'Smart Scan & Allow Signed Apps (Admin)'; Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'smart-scan'; RequiresAdmin = $true  },
                @{ Id = 'scan-path';  MenuKey = '2'; Label = 'Scan a Specific Folder (Admin)';          Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'scan-path';  RequiresAdmin = $true  },
                @{ Id = 'add-app';    MenuKey = '3'; Label = 'Add Single Executable Manually (Admin)';  Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'add-app';    RequiresAdmin = $true  }
            )
        },
        @{
            MenuKey     = '2'
            ModuleId    = 'allowlist'
            Name        = 'Manage Allowlist'
            Description = 'List, remove, or clear exclusions'
            Optional    = $false
            Items       = @(
                @{ Id = 'list-apps';  MenuKey = '1'; Label = 'View Current Allowed Apps (Admin)';    Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'list-apps';  RequiresAdmin = $true  },
                @{ Id = 'remove-app'; MenuKey = '2'; Label = 'Remove an Allowed App (Admin)';        Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'remove-app'; RequiresAdmin = $true  },
                @{ Id = 'clear-apps'; MenuKey = '3'; Label = 'Clear All Allowed Apps (Admin)';       Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'clear-apps'; RequiresAdmin = $true  }
            )
        },
        @{
            MenuKey     = '3'
            ModuleId    = 'backup'
            Name        = 'Backup & Restore'
            Description = 'Export or import JSON snapshots'
            Optional    = $false
            Items       = @(
                @{ Id = 'export-backup'; MenuKey = '1'; Label = 'Export Exclusions to JSON (Admin)';       Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'export-backup'; RequiresAdmin = $true  },
                @{ Id = 'import-backup'; MenuKey = '2'; Label = 'Import Exclusions from JSON (Admin)';     Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'import-backup'; RequiresAdmin = $true  }
            )
        },
        @{
            MenuKey     = '4'
            ModuleId    = 'diagnostics'
            Name        = 'Diagnostics'
            Description = 'CFA status, policy, effective config, logs'
            Optional    = $false
            Items       = @(
                @{ Id = 'cfa-status';   MenuKey = '1'; Label = 'CFA Status & Protected Folders (Admin)'; Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'cfa-status';   RequiresAdmin = $true  },
                @{ Id = 'policy-report'; MenuKey = '2'; Label = 'Policy & Tamper Protection Report';    Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'policy-report'; RequiresAdmin = $false },
                @{ Id = 'config-info';  MenuKey = '3'; Label = 'Show Effective Configuration';          Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'config-info';  RequiresAdmin = $false },
                @{ Id = 'log-info';     MenuKey = '4'; Label = 'Show Log Location & Recent Entries';    Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'log-info';     RequiresAdmin = $false }
            )
        },
        @{
            MenuKey     = '5'
            ModuleId    = 'automation'
            Name        = 'Automation'
            Description = 'Scheduled smart scans via Task Scheduler'
            Optional    = $false
            Items       = @(
                @{ Id = 'schedule-install'; MenuKey = '1'; Label = 'Install Daily/Weekly Auto-Allow Task (Admin)'; Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'schedule-install'; RequiresAdmin = $true  },
                @{ Id = 'schedule-remove';  MenuKey = '2'; Label = 'Remove Auto-Allow Task (Admin)';              Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'schedule-remove';  RequiresAdmin = $true  },
                @{ Id = 'schedule-status';  MenuKey = '3'; Label = 'Show Auto-Allow Task Status';                  Type = 'PowerShell'; Script = 'ps\cfa.ps1'; Action = 'schedule-status';  RequiresAdmin = $false }
            )
        }
    )

    foreach ($module in $builtIn) {
        $modules.Add($module)
    }

    # Auto-discover drop-in pluggable modules under scripts\modules\*.ps1
    if ($ModulesDir -and (Test-Path -LiteralPath $ModulesDir)) {
        $pluginFiles = Get-ChildItem -LiteralPath $ModulesDir -Filter '*.ps1' -File -ErrorAction SilentlyContinue |
            Where-Object { -not $_.Name.StartsWith('_') -and -not $_.Name.EndsWith('.disabled.ps1') } |
            Sort-Object Name

        foreach ($file in $pluginFiles) {
            $loaded = & $file.FullName
            if ($loaded -is [hashtable] -and $loaded.ContainsKey('ModuleId') -and $loaded.ContainsKey('Items')) {
                $modules.Add($loaded)
            }
        }
    }

    return @($modules)
}

function Find-CfaAction {
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [string]$ActionId
    )

    $needle = $ActionId.Trim().ToLowerInvariant()
    foreach ($module in (Get-CfaCatalog)) {
        foreach ($item in $module.Items) {
            if ($item.Id.ToLowerInvariant() -eq $needle) {
                return $item
            }
            if ($item.ContainsKey('ShortAlias') -and $item.ShortAlias.ToLowerInvariant() -eq $needle) {
                return $item
            }
        }
    }
    return $null
}

function Search-CfaCatalog {
    [CmdletBinding()]
    param(
        [string]$Query = ''
    )

    $q = $Query.Trim().ToLowerInvariant()
    $results = [System.Collections.Generic.List[hashtable]]::new()
    foreach ($module in (Get-CfaCatalog)) {
        foreach ($item in $module.Items) {
            if ([string]::IsNullOrWhiteSpace($q) -or
                $item.Id.ToLowerInvariant().Contains($q) -or
                $item.Label.ToLowerInvariant().Contains($q) -or
                $module.Name.ToLowerInvariant().Contains($q) -or
                $module.ModuleId.ToLowerInvariant().Contains($q)) {
                $results.Add(@{
                    ModuleName = $module.Name
                    ModuleId   = $module.ModuleId
                    Item       = $item
                })
            }
        }
    }
    return @($results)
}
