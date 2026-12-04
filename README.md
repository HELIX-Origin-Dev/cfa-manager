# CFA Exclusion Manager (Windows Defender Controlled Folder Access)

A portable **PowerShell 7.x** CLI and interactive terminal UI for managing **Windows Defender Controlled Folder Access (CFA)** allowed applications. It scans for signed executables, keeps the allowlist clean, backs exclusions up as checksum-verified JSON, schedules recurring refreshes, and exposes every operation through both a compact keyboard-driven TUI and headless CLI flags.

1. **Sleek interactive terminal UI** — Run `CFAManager.bat` for a flicker-free, keyboard-driven menu (`↑/↓` navigation, `1`–`9` hotkeys, `/` live search, live `D` Dry-Run and `L` Log toggles, status toasts).
2. **Direct headless CLI** — Run `--run <action-id>`, `--search <query>`, `--list`, `--export`, `--import`, `--policy-report`, `--schedule-install`, `--dry-run`, `--no-pause`, `--log`, and more without opening the menu.
3. **Safe by design** — Dry-run previews, scoped UAC elevation, Authenticode verification, SHA-256 backup manifests, validated configuration, structured results, and optional daily logs.
4. **Policy-aware reporting** — Explain Group Policy, Tamper Protection, and Defender service blockers with remediation hints before a change fails.
5. **Automation & import safety** — Register a Daily/Weekly smart-scan task and preview an add/unchanged/retained diff before restoring a snapshot.

## Preview

![CFA Exclusion Manager interactive terminal UI](docs/images/tui-preview.png)

## Requirements

- Windows 10/11 (`x64` or `ARM64`) with Microsoft Defender.
- **PowerShell 7.x (`pwsh.exe`)** — Windows PowerShell 5.1 is not supported.

  ```powershell
  winget install --id Microsoft.PowerShell --source winget
  ```

- **Administrator privileges** only for actions that read or change CFA preferences or manage scheduled tasks. The TUI starts as a standard user and elevates per action; CLI actions follow the same rule.

## CLI usage

```bat
CFAManager.bat                                   :: Open the interactive PowerShell 7 TUI
CFAManager.bat --list                            :: List all 5 modules and 15 action IDs
CFAManager.bat --search <query>                  :: Search actions by keyword, module, or ID
CFAManager.bat --run <action-id> [options]       :: Run an action directly (no menu)
CFAManager.bat --export [path]                   :: Export CFA exclusions to JSON + SHA-256 manifest
CFAManager.bat --import [path]                   :: Verify and import CFA exclusions from JSON
CFAManager.bat --policy-report                   :: Explain policy / Tamper Protection blockers
CFAManager.bat --schedule-status [options]       :: Show the scheduled auto-allow task
CFAManager.bat --schedule-install [options]      :: Register the Daily/Weekly auto-allow task
CFAManager.bat --schedule-remove [options]       :: Remove the auto-allow task
CFAManager.bat --help                            :: Show CLI help and examples
```

Useful flags:

- `--dry-run` / `--what-if` — Preview any action with zero Defender changes.
- `--no-pause` — Skip trailing pause prompts.
- `--log [path]` — Write timestamped diagnostic logs (`logs\cfa-manager-YYYY-MM-DD.log`, 14-day pruning).
- `--path <path>` — Target a folder or `.exe` for scan/add/remove/export/import.
- `--yes` — Skip confirmation prompts for mutating actions.
- `--elevate` — Force per-action elevation, including dry-runs.
- `--diff-limit <0-200>` — Import diff lines to show (`0` = summary counts only).
- `--verify-checksums` / `--no-verify-checksums` — Override manifest verification for one import.
- `--task-name`, `--frequency`, `--time`, `--days` — Override scheduled-task settings for a command.

## Module catalog (5 modules · 15 actions)

### 1. Scan & Allow
- `smart-scan` (Admin) — Multi-drive discovery of signed executables with Authenticode verification
- `scan-path` (Admin) — Scan one folder or `.exe`
- `add-app` (Admin) — Add a single executable manually

### 2. Manage Allowlist
- `list-apps` (Admin) — View allowed applications with `[OK]` / `[MISSING]` path checks
- `remove-app` (Admin) — Remove an allowed app by path or leaf name
- `clear-apps` (Admin) — Clear the entire CFA allowlist after a typed confirmation

### 3. Backup & Restore
- `export-backup` (Admin) — Export allowed apps and protected folders to JSON with a `.sha256` manifest
- `import-backup` (Admin) — Verify the manifest and preview an add/unchanged/retained diff before restoring

### 4. Diagnostics
- `cfa-status` (Admin) — CFA mode, allowed-app count, and protected folders
- `policy-report` — Group Policy, Tamper Protection, and Defender service findings (standard user)
- `config-info` — Effective configuration and parser warnings (standard user)
- `log-info` — Log path, size, timestamp, and recent entries (standard user)

### 5. Automation
- `schedule-install` (Admin) — Register a Daily/Weekly smart-scan task that runs as SYSTEM
- `schedule-remove` (Admin) — Unregister the auto-allow task
- `schedule-status` — Show the configured plan and last/next run (standard user)

## Folder layout

```text
cfa-manager/
├── CFAManager.bat              # Bootstrapper: UTF-8, pwsh lookup, standard-user launch
├── config.ini                  # Scan roots, depth, regex filters, retention, automation
├── README.txt                  # Plain-text guide shipped in release ZIPs
├── LICENSE
├── book.toml                   # mdBook documentation site
├── .github/                    # CI, release, Pages, issue/PR automation
├── docs/                       # User and developer documentation
├── scripts/
│   ├── _common.bat             # Shared pwsh lookup and UAC helpers
│   ├── menu.ps1                # CLI dispatcher and interactive TUI
│   ├── catalog.ps1             # Single source of truth + plugin discovery
│   ├── config.ps1              # Hardened INI parser
│   ├── logger.ps1              # Optional daily diagnostic logger
│   ├── tui.ps1                 # ANSI palette, frames, progress bar
│   ├── cfa_core.ps1            # Scan, Authenticode, mutations, backups, policy, scheduler
│   ├── ps/cfa.ps1              # Action dispatcher (in-process or elevated)
│   └── modules/                # Drop-in pluggable modules
└── tests/                      # Pester 5+ suite
```

## Configuration

Edit `config.ini` beside `CFAManager.bat`. Invalid values fall back to safe defaults and surface as warnings in `config-info`.

| Key | Default | Purpose |
| :--- | :--- | :--- |
| `DryRun` | `false` | Start every action in preview mode |
| `EnableLogging` | `true` | Enable the daily log by default |
| `LogRetentionDays` | `14` | Days of logs to keep (`0` disables pruning) |
| `BackupRetentionDays` | `30` | Days of automatic backups to keep (`0` disables pruning) |
| `VerifyBackupChecksums` | `true` | Verify the SHA-256 manifest before an import |
| `DiffPreviewLimit` | `20` | Import diff lines shown (`0` = counts only) |
| `ScanDepth` | `3` | Folder recursion depth (`0`–`10`) |
| `RelativePaths` | `Program Files,Program Files (x86),Games,Apps,Tools,Portable` | Roots scanned on each drive |
| `ScanUserLocalPrograms` | `true` | Also scan `%LocalAppData%\Programs` |
| `SkipFolderPattern` | Windows/OEM regex | Folders excluded from discovery |
| `IgnoreBinaryPattern` | Helper-binary regex | File names excluded from discovery |
| `CustomAllowNames` | Common portable tools | Names trusted without Authenticode |

### Automation settings

The `[Automation]` keys are **blank by default** so the TUI can prompt for them. Headless CLI commands use the documented fallbacks and accept per-command overrides.

| Key | Blank behavior | CLI fallback | Override |
| :--- | :--- | :--- | :--- |
| `ScheduleTaskName` | Prompt in TUI | `CFA Exclusion Manager Auto-Allow` | `--task-name` |
| `ScheduleFrequency` | Prompt in TUI | `Daily` | `--frequency Daily\|Weekly` |
| `ScheduleTime` | Prompt in TUI | `03:00` | `--time HH:mm` |
| `ScheduleDaysOfWeek` | Prompt for Weekly | `Sunday` | `--days Monday,Wednesday` |

## Documentation & project policies

- [Getting Started](docs/user/getting-started.md) · [CLI Reference](docs/user/cli-reference.md) · [Automation & Integrity](docs/user/automation-and-integrity.md) · [Troubleshooting](docs/user/troubleshooting.md)
- [Architecture](docs/developer/architecture.md) · [Extending Modules](docs/developer/extending.md) · [Release Packaging](docs/developer/release-packaging.md)
- [Changelog](CHANGELOG.md) · [Roadmap](ROADMAP.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Privacy](PRIVACY.md) · [Support](SUPPORT.md) · [License](LICENSE)

## Security

CFA changes require Administrator rights. The tool requests elevation only when needed, verifies Authenticode signatures before automatic additions, and never writes Defender preferences during a dry-run. Exports write a sidecar SHA-256 manifest, and imports block on a mismatch unless verification is explicitly disabled. Scheduled tasks run as SYSTEM with highest privileges. Report vulnerabilities privately as described in [SECURITY.md](SECURITY.md).
