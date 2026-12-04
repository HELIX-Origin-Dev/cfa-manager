<#
.SYNOPSIS
    Example drop-in pluggable module for CFA Exclusion Manager.
.DESCRIPTION
    Rename this file to 10_custom.ps1 (removing the .disabled suffix) to have
    scripts\catalog.ps1 automatically discover it. Return a module hashtable with
    MenuKey, ModuleId, Name, Description, Optional, and Items.

    Each item must include Id, MenuKey, Label, Type, Script, Action, and
    RequiresAdmin. The built-in dispatcher currently supports the actions listed
    in scripts\ps\cfa.ps1; add your handler there before publishing a module.
#>

@{
    MenuKey     = '9'
    ModuleId    = 'custom'
    Name        = 'Custom Pack'
    Description = 'Example pluggable module (disabled by default)'
    Optional    = $true
    Items       = @(
        @{
            Id            = 'custom-example'
            MenuKey       = '1'
            Label         = 'Example Custom Action'
            Type          = 'PowerShell'
            Script        = 'ps\cfa.ps1'
            Action        = 'config-info'
            RequiresAdmin = $false
        }
    )
}
