# Extending Modules & Actions

## Adding a drop-in pluggable module

Any file matching `scripts\modules\*.ps1` that does **not** start with `_` and does **not** end with `.disabled.ps1` is loaded by `scripts\catalog.ps1`.

1. Copy `scripts\modules\_example.disabled.ps1` to e.g. `scripts\modules\10_custom.ps1`.
2. Return a module hashtable with `MenuKey`, `ModuleId`, `Name`, `Description`, `Optional`, and `Items`.
3. Each item must include `Id`, `MenuKey`, `Label`, `Type`, `Script`, `Action`, and `RequiresAdmin`.
4. Run `CFAManager.bat --list` to confirm discovery.

```powershell
@{
    MenuKey     = '9'
    ModuleId    = 'custom'
    Name        = 'Custom Pack'
    Description = 'Local team actions'
    Optional    = $true
    Items       = @(
        @{
            Id            = 'custom-info'
            MenuKey       = '1'
            Label         = 'Custom Info'
            Type          = 'PowerShell'
            Script        = 'ps\cfa.ps1'
            Action        = 'config-info'
            RequiresAdmin = $false
        }
    )
}
```

> A catalog entry only makes an action visible. The action ID must also be handled by `scripts\ps\cfa.ps1` (see below) or it will fail at dispatch time.

## Adding a new built-in action

1. **Implement the domain logic** in `scripts\cfa_core.ps1`:
   - Accept `$Config` and any action-specific inputs.
   - Honor `-DryRun` and avoid Defender writes while previewing.
   - Return `New-CfaActionResult` with accurate counts, a `Toast` message, and a `Kind`.

2. **Register the action** in `scripts\catalog.ps1`:

   ```powershell
   @{
       Id            = 'my-action'
       MenuKey       = '4'
       Label         = 'My Action (Admin)'
       Type          = 'PowerShell'
       Script        = 'ps\cfa.ps1'
       Action        = 'my-action'
       RequiresAdmin = $true
   }
   ```

3. **Handle the action ID** in the `switch` inside `scripts\ps\cfa.ps1`:

   ```powershell
   'my-action' { $result = Invoke-CfaMyAction -Config $Config -Path $Path -DryRun:$DryRun -Yes:$Yes }
   ```

4. **Extend the CLI surface** only if the action needs a dedicated top-level flag. Generic actions already work through `--run my-action --path <path> --dry-run`.
5. **Update the docs and changelog** — `README.md`, `README.txt`, `docs\User\cli-reference.md`, and `CHANGELOG.md` under `[Unreleased]`.

## Conventions

- Target **PowerShell 7.x** only. Do not add Windows PowerShell 5.1 fallbacks.
- Mark any action that reads or writes `Get-MpPreference` / `Add-MpPreference` / `Remove-MpPreference` as `RequiresAdmin = $true`.
- Keep `.ps1`, `.bat`, and `.txt` files on **CRLF** line endings; Markdown uses **LF**.
- Use `Write-CfaLog` for meaningful ADD/REMOVE/SKIP/ERROR events.
- Never let an expected domain failure throw out of the dispatcher; return a structured result instead.
- Keep progress output through `Write-CfaScanProgress` so redraws stay throttled.

## Testing an action

```powershell
# Syntax check every script
Get-ChildItem .\scripts -Recurse -Filter *.ps1 | ForEach-Object {
    $e = $null; $t = $null
    [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$t, [ref]$e) | Out-Null
    if ($e.Count) { throw "$($_.FullName): $($e[0].Message)" }
}

# Exercise the new action safely
.\CFAManager.bat --search my-action
.\CFAManager.bat --run my-action --dry-run --no-pause
```

Run the Pester suite before opening a pull request:

```powershell
Invoke-Pester -Path .\tests\CFAManager.Tests.ps1 -Output Detailed
```
