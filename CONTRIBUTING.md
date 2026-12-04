# Contributing

Contributions are welcome — whether fixing bugs, adding CFA actions, building pluggable tool packs, or expanding documentation.

---

## Development requirements

- Windows 10/11 (`x64` or `ARM64`)
- **PowerShell 7.x (`pwsh.exe`)** — Windows PowerShell 5.1 is not supported
- Git

---

## Coding standards

1. **Maintain the single source of truth** (see [docs/developer/architecture.md](docs/developer/architecture.md)):
   - Register built-in actions in `scripts\catalog.ps1`; optional packs belong under `scripts\modules\*.ps1`.
   - Every action must work through both the interactive menu and `--run <id>`, and must honor `--dry-run`.
2. **PowerShell 7.x first and safe defaults:**
   - Target PowerShell 7.x (`pwsh.exe`) for all `.ps1` scripts.
   - Mark every action that reads or writes `Get-MpPreference` / `Add-MpPreference` / `Remove-MpPreference` as `RequiresAdmin = $true`.
   - Destructive actions must require explicit confirmation unless `--yes` is supplied.
   - Never write Defender preferences during a dry-run.
3. **Preserve Windows CRLF line endings:**
   - `.bat`, `.ps1`, `.txt`, and `.ini` files must use CRLF (enforced via `.gitattributes`).
   - Markdown files use LF.
4. **Preserve `README.txt`:**
   - `README.txt` ships inside standalone release ZIPs. Update it alongside `README.md` and `docs\` when user-facing behavior changes.
5. **Keep failures structured:**
   - Expected domain failures should return a `New-CfaActionResult` with `Kind='err'` or `Kind='warn'`, not an unhandled exception.

---

## Testing changes locally

Run safe checks before opening a pull request:

```powershell
.\CFAManager.bat --help
.\CFAManager.bat --list
.\CFAManager.bat --run config-info --no-pause
.\CFAManager.bat --run smart-scan --dry-run --no-pause
```

If Pester 5 is installed locally:

```powershell
Invoke-Pester -Path .\tests\CFAManager.Tests.ps1 -Output Detailed
```

---

## Pull request process

1. Fork the repository and create a focused feature/fix branch.
2. Make your changes and update relevant docs (`README.md`, `README.txt`, `docs\`, `CHANGELOG.md` under `[Unreleased]`).
3. Submit a pull request using the repository PR template with verification evidence.
