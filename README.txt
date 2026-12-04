================================================================================
CFA Exclusion Manager (PowerShell 7.x)
================================================================================

A portable PowerShell 7.x CLI and interactive TUI for managing Windows Defender
Controlled Folder Access (CFA) allowed applications. Scans for signed
executables, keeps the allowlist clean, backs exclusions up as checksum-verified
JSON, schedules recurring refreshes, and exposes every operation through a
compact menu or headless CLI flags.


REQUIREMENTS
--------------------------------------------------------------------------------
- Windows 10/11 (x64 or ARM64) with Microsoft Defender.
- PowerShell 7.x (pwsh.exe) in PATH.
  * PowerShell 7.x is the only supported runtime; Windows PowerShell 5.1 is
    not supported.
  * Install via winget:  winget install --id Microsoft.PowerShell --source winget
- Administrator privileges.
  * Required to read or write CFA preferences.
  * The interactive menu starts as a standard user; ADMIN actions elevate per action.
  * CLI actions elevate per action; dry-runs stay unelevated unless --elevate.


RELEASE PACKAGE STRUCTURE
--------------------------------------------------------------------------------
{ROOT}\
|-- README.txt                          (this release guide)
|-- CFAManager.bat                     (TUI menu & CLI entrypoint)
|-- config.ini                         (scan roots, depth, filters, retention)
`-- scripts\
    |-- _common.bat                    (shared pwsh lookup & UAC helpers)
    |-- catalog.ps1                    (single-source catalog + search + plugins)
    |-- config.ps1                     (hardened INI parser)
    |-- logger.ps1                     (optional daily logger + retention)
    |-- menu.ps1                       (CLI dispatcher & compact TUI)
    |-- tui.ps1                        (ANSI palette, frames, progress bar)
    |-- cfa_core.ps1                   (scan, backups, policy, scheduler)
    |-- ps\
    |   `-- cfa.ps1                    (action dispatcher; in-process or elevated)
    `-- modules\
        `-- _example.disabled.ps1      (template for custom user modules)

The runtime creates logs\ and backups\ automatically.


QUICK START
--------------------------------------------------------------------------------
1. Interactive TUI Menu:
   Run CFAManager.bat
   - Arrow keys (or j/k) move, Enter opens/runs, 1-9 jump directly
   - Press '/' to live-search across all actions
   - Press 'D' to toggle Dry-Run preview mode
   - Press 'L' to toggle logging
   - Press 'B'/Esc to go back, 'Q' to quit

2. Direct CLI / Search / Dry-Run Execution:
     CFAManager.bat --list
     CFAManager.bat --search scan
     CFAManager.bat --run cfa-status
     CFAManager.bat --run config-info
     CFAManager.bat --run smart-scan --dry-run --no-pause
     CFAManager.bat --run scan-path --path "D:\Games\MyGame" --dry-run
     CFAManager.bat --export
     CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --yes

3. Policy, automation, and import preview:
     CFAManager.bat --policy-report
     CFAManager.bat --schedule-status
     CFAManager.bat --schedule-install --frequency Weekly --time 03:30 --days Saturday,Sunday --dry-run
     CFAManager.bat --schedule-install --yes
     CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --diff-limit 40 --yes

4. Custom Drop-In Modules:
   Copy scripts\modules\_example.disabled.ps1 to e.g.
   scripts\modules\10_custom.ps1 and register actions the same way as the
   built-in catalog. See README.md and docs\developer\extending.md.


ACTION IDS (5 modules, 15 actions)
--------------------------------------------------------------------------------
Scan & Allow:
  smart-scan      Smart scan & allow signed applications (Admin)
  scan-path       Scan a specific folder or .exe (Admin)
  add-app         Add a single executable manually (Admin)

Manage Allowlist:
  list-apps       View current allowed apps (Admin)
  remove-app      Remove an allowed app (Admin)
  clear-apps      Clear all allowed apps (Admin)

Backup & Restore:
  export-backup   Export exclusions to JSON + SHA-256 manifest (Admin)
  import-backup   Verify manifest, preview diff, import JSON (Admin)

Diagnostics:
  cfa-status      CFA status & protected folders (Admin)
  policy-report   Group Policy / Tamper Protection findings
  config-info     Show effective configuration
  log-info        Show log location & recent entries

Automation:
  schedule-install  Register Daily/Weekly auto-allow task (Admin)
  schedule-remove   Remove the auto-allow task (Admin)
  schedule-status   Show configured plan and last/next run


CLI OPTIONS
--------------------------------------------------------------------------------
  --dry-run, --what-if      Preview changes without modifying Defender
  --no-pause                Skip trailing pause prompts
  --log [path]              Enable diagnostic logging
  --config <path>           Use an alternate config.ini
  --path <path>             Target path for scan/add/remove/export/import
  --yes                     Skip confirmation prompts
  --elevate                 Force per-action elevation, including dry-runs
  --diff-limit <0-200>      Import diff lines (0 = summary counts only)
  --verify-checksums        Force manifest verification for this import
  --no-verify-checksums     Skip manifest verification for this import
  --task-name <name>        Scheduled task name
  --frequency <f>           Daily or Weekly
  --time <HH:mm>            24-hour local start time
  --days <list>             Comma-separated days for Weekly schedules
  --policy-report           Shortcut for --run policy-report
  --schedule-status         Shortcut for --run schedule-status
  --schedule-install        Shortcut for --run schedule-install
  --schedule-remove         Shortcut for --run schedule-remove


CONFIGURATION (config.ini)
--------------------------------------------------------------------------------
  DryRun=false
  EnableLogging=true
  LogRetentionDays=14
  BackupRetentionDays=30
  VerifyBackupChecksums=true
  DiffPreviewLimit=20
  ScanDepth=3
  RelativePaths=Program Files,Program Files (x86),Games,Apps,Tools,Portable
  ScanUserLocalPrograms=true
  SkipFolderPattern=<Windows/OEM folder regex>
  IgnoreBinaryPattern=<helper binary regex>
  CustomAllowNames=7zFM.exe,7z.exe,ShareX.exe,obs64.exe,Notepad++.exe,qbittorrent.exe

Invalid values fall back to safe defaults and are reported by config-info.

[Automation] keys are blank by default so the TUI can prompt for them:
  ScheduleTaskName       (CLI fallback: CFA Exclusion Manager Auto-Allow)
  ScheduleFrequency      (CLI fallback: Daily)
  ScheduleTime           (CLI fallback: 03:00)
  ScheduleDaysOfWeek     (CLI fallback: Sunday)
Override per command with --task-name, --frequency, --time, and --days.


SAFETY NOTES
--------------------------------------------------------------------------------
- Dry-run previews never write Defender preferences.
- Only validly signed executables are added automatically; unsigned candidates
  are counted and skipped.
- CustomAllowNames trust is applied by file name; use it only for known tools.
- clear-apps requires typing YES interactively, or --yes in CLI automation.
- Exports write <backup>.json.sha256 beside the snapshot.
- Imports verify the manifest by default. A mismatch or unreadable manifest
  blocks the restore; a missing manifest warns and proceeds unverified.
- Import shows an add/unchanged/retained diff and only adds entries; it never
  removes current allowlist entries.
- Scheduled tasks run as SYSTEM with highest privileges and can be removed with
  schedule-remove.
- Diagnostic logs live in logs\cfa-manager-YYYY-MM-DD.log and are pruned after
  LogRetentionDays (default 14).
- Automatic JSON backups live in backups\ and are pruned after
  BackupRetentionDays (default 30).


LICENSE
--------------------------------------------------------------------------------
MIT License. See LICENSE in the repository. Release ZIPs exclude repository
documentation, tests, and automation files.
