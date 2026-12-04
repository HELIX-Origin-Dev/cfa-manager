# Architecture

CFA Exclusion Manager uses a single-source-of-truth catalog so the interactive TUI, `/` live search, headless CLI, and pluggable modules stay synchronized.

```mermaid
flowchart TD
    Entry["CFAManager.bat"] --> Common["scripts/_common.bat (pwsh lookup)"]
    Entry --> Menu["scripts/menu.ps1 (CLI + TUI + Search)"]
    Catalog["scripts/catalog.ps1"] --> Menu
    Plugins["scripts/modules/*.ps1"] --> Catalog
    Menu --> Dispatcher["scripts/ps/cfa.ps1 (action dispatcher)"]
    Dispatcher --> Core["scripts/cfa_core.ps1 (CFA domain logic)"]
    Menu --> Config["scripts/config.ps1"]
    Menu --> Logger["scripts/logger.ps1"]
    Menu --> Tui["scripts/tui.ps1"]
    Dispatcher --> Config
    Dispatcher --> Logger
    Dispatcher --> Tui
    Core --> Defender["Microsoft Defender CFA cmdlets"]
    Core --> Policy["CFA Group Policy registry + WinDefend"]
    Core --> Tasks["Windows Task Scheduler"]
    Core --> Manifests["SHA-256 sidecar manifests"]
```

## Key components

- **`CFAManager.bat`** — Thin bootstrapper. Sets UTF-8 (`chcp 65001`), locates `pwsh.exe` through `scripts\_common.bat`, rejects Windows PowerShell 5.1, and starts the TUI as a standard user. ADMIN actions elevate individually inside `menu.ps1`.
- **`scripts\_common.bat`** — Shared `find_pwsh`, `require_admin`, and `banner` helpers for Batch launchers.
- **`scripts\menu.ps1`** — Dual-mode PowerShell 7 entrypoint. Parses CLI flags and dispatches `--run`, `--search`, `--list`, `--help`, `--export`, `--import`, `--policy-report`, and the three schedule modes; with no flags it enters the compact TUI with `/` live search, `D` Dry-Run, and `L` Log toggles.
- **`scripts\catalog.ps1`** — Defines the five built-in modules and 15 actions, exposes `Find-CfaAction` and `Search-CfaCatalog`, and auto-discovers drop-in modules under `scripts\modules\*.ps1`.
- **`scripts\ps\cfa.ps1`** — Action dispatcher. Invoked in-process by the TUI (`NoPause`, `Interactive`) and as a standalone elevated process for CLI actions (`Standalone`). Applies per-command overrides for schedule, diff, and checksum settings, then returns one structured result object.
- **`scripts\cfa_core.ps1`** — Domain logic: multi-drive discovery, Authenticode verification, CFA allowlist mutations, JSON backup/restore, SHA-256 backup manifests, import diffs, policy reporting, and Task Scheduler management.
- **`scripts\config.ps1`** — Hardened INI parser with bounded integers, regex validation, safe defaults, blank automation settings preserved as unset, and a `Warnings` collection.
- **`scripts\logger.ps1`** — Optional daily logger using global state so an in-process dispatcher reload never resets the active session.
- **`scripts\tui.ps1`** — ANSI palette, compact box-drawn header/footer helpers, truncated text, and a throttled inline progress bar.
- **`scripts\modules\*.ps1`** — Optional pluggable packs. Files starting with `_` or ending in `.disabled.ps1` are ignored.

## Dispatch and elevation flow

1. `menu.ps1` resolves configuration, optional logging, and the catalog.
2. For a CLI action, it checks `RequiresAdmin`. If elevation is needed and the process is not already elevated, it relaunches `scripts\ps\cfa.ps1` with the same action parameters via `Start-Process -Verb RunAs` and waits for the exit code.
3. For the TUI, the menu itself stays standard-user. Non-admin and dry-run actions are dot-dispatched in-process with `-NoPause`; an ADMIN action launched from a non-elevated menu uses the same elevated standalone dispatcher as the CLI, with `-Interactive` forwarded for schedule prompts.
4. The dispatcher validates inputs, calls the matching `cfa_core.ps1` function, logs failures, and returns a `New-CfaActionResult` object with counts, `Kind` (`ok`, `warn`, `err`, `info`), and a toast message.
5. `menu.ps1` renders that toast and refreshes the CFA status pill.

## State and safety

- **Global logger state** — `$global:CfaLogEnabled` and `$global:CfaLogPath` are guarded on load so re-dot-sourcing modules does not lose an active log session.
- **Structured results** — Mutating functions never throw for expected domain failures; they return a result with `Kind='err'` or `Kind='warn'`, keeping the TUI stable.
- **Dry-run contract** — Every mutating action honors `-DryRun` and avoids Defender writes. Read-only previews degrade gracefully when CFA preferences are unreadable without elevation.
- **Optimizations** — Custom allowlist names skip Authenticode, progress redraws are throttled to ~75 ms, and each scan reads CFA status once.
- **Validated configuration** — Out-of-range integers are clamped, invalid regexes keep their defaults, and all issues surface through `config-info`.
- **Blank automation keys** — Empty `[Automation]` values stay unset instead of warning. `Get-CfaSchedulePlan` resolves CLI overrides, config values, then documented fallbacks. The TUI passes `-Interactive` to prompt for unset values; headless CLI never prompts.
- **Manifest verification** — `Write-CfaBackupManifest` writes `<backup>.json.sha256` after export. `Test-CfaBackupManifest` returns `valid`, `missing`, `mismatch`, or `unreadable`; import blocks on the latter two and warns on a missing manifest. `--verify-checksums` and `--no-verify-checksums` override config per command.
- **Import diff** — `Get-CfaImportDiff` compares current and incoming paths case-insensitively and returns `Add`, `Unchanged`, and `Retained` lists. Imports only add entries, and `Write-CfaImportDiff` caps output at `DiffPreviewLimit`.
- **Policy reporting** — `Get-CfaPolicyState` reads the CFA Group Policy key, Tamper Protection, the WinDefend service, and effective CFA status with guarded failures, so a standard user can still run diagnostics.
- **Scheduled scans** — `Invoke-CfaScheduleInstall` builds a SYSTEM task that calls `scripts\menu.ps1 --run smart-scan --yes --no-pause`. Dry-runs print the plan and never register or unregister a task.
