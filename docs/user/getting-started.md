# Getting Started

## Prerequisites

- **Windows 10/11** (`x64` or `ARM64`) with Microsoft Defender enabled.
- **PowerShell 7.x (`pwsh.exe`)** — PowerShell 7 is the only supported runtime; Windows PowerShell 5.1 is not supported. Install via WinGet:

  ```powershell
  winget install --id Microsoft.PowerShell --source winget
  ```

- **Administrator privileges only when an action needs them** — Reading or changing Controlled Folder Access preferences and installing/removing scheduled tasks require elevation. The TUI starts as a standard user and elevates individual ADMIN actions; CLI actions follow the same rule.

> Controlled Folder Access is a Microsoft Defender feature. If Defender is disabled or managed by another security product, CFA preference cmdlets may be unavailable.

## Install

1. Clone or copy the repository. When releases are published, you can instead download a release ZIP (`cfa-manager-vX.Y.Z.zip`).
2. Extract it anywhere, for example `D:\Tools\cfa-manager`.
3. Keep `CFAManager.bat`, `config.ini`, `README.txt`, and the `scripts\` folder together.

The runtime creates `logs\` and `backups\` automatically on first use.

## Option 1: Interactive terminal UI

Double-click **`CFAManager.bat`** (or run it from a terminal). The compact menu opens as a standard user. When you choose an `ADMIN` action, the tool requests UAC elevation for that action only; dry-runs stay in the original window.

Keyboard controls:

| Key | Action |
| :--- | :--- |
| `↑` / `↓` or `j` / `k` | Move selection |
| `Enter` | Open a module or run an action |
| `1`–`9` | Jump directly to a module or action |
| `/` | Live search across every action |
| `D` | Toggle Dry-Run preview mode (zero Defender changes) |
| `L` | Toggle the daily diagnostic log |
| `B` / `Esc` / `←` | Return to the previous menu |
| `Q` | Quit |

Status toasts at the bottom of the screen summarize the result of each action.

## Option 2: Headless CLI

Run actions directly without opening the menu:

```bat
CFAManager.bat --list
CFAManager.bat --search scan
CFAManager.bat --run config-info
CFAManager.bat --run cfa-status
CFAManager.bat --run smart-scan --dry-run --no-pause
CFAManager.bat --policy-report
CFAManager.bat --schedule-status
```

See the [CLI reference](cli-reference.md) for every flag and action ID, and [Automation & Integrity](automation-and-integrity.md) for scheduled scans, policy reporting, backup manifests, and import diffs.

## Safe first run

Preview before you change anything:

```bat
CFAManager.bat --list
CFAManager.bat --run cfa-status
CFAManager.bat --run smart-scan --dry-run --no-pause
```

Dry-run mode discovers candidates and reports what would be added, but never writes Defender preferences. For mutating actions, dry-runs also stay unelevated unless you explicitly pass `--elevate`.

## How scanning works

- **Smart scan** walks every local fixed drive and checks the roots listed in `RelativePaths` (`Program Files`, `Program Files (x86)`, `Games`, `Apps`, `Tools`, `Portable` by default), plus `%LocalAppData%\Programs` for each user when `ScanUserLocalPrograms=true`.
- Folder recursion is bounded by `ScanDepth` (default `3`).
- `SkipFolderPattern` and `IgnoreBinaryPattern` filter out Windows/OEM folders and noisy helper binaries such as uninstallers and updaters.
- Each candidate is verified with Authenticode. Unsigned or invalidly signed executables are skipped and counted.
- Executables whose file name appears in `CustomAllowNames` are trusted without an Authenticode check, which is useful for known portable tools.

## Configuration

Edit `config.ini` beside `CFAManager.bat`. Invalid values never abort the session: the parser falls back to safe defaults and reports warnings, which are shown by **Diagnostics → Show Effective Configuration** (`config-info`).

Key settings:

| Key | Default | Purpose |
| :--- | :--- | :--- |
| `DryRun` | `false` | Start every action in preview mode |
| `EnableLogging` | `true` | Write the daily diagnostic log by default |
| `LogRetentionDays` | `14` | Days of daily logs to keep (`0` disables pruning) |
| `BackupRetentionDays` | `30` | Days of automatic JSON backups to keep (`0` disables pruning) |
| `VerifyBackupChecksums` | `true` | Verify the SHA-256 manifest beside a snapshot before importing |
| `DiffPreviewLimit` | `20` | Import diff lines to display (`0` shows summary counts only) |
| `ScanDepth` | `3` | Folder recursion depth (clamped to `0`–`10`) |
| `RelativePaths` | `Program Files,Program Files (x86),Games,Apps,Tools,Portable` | Roots checked on each drive |
| `ScanUserLocalPrograms` | `true` | Also scan `%LocalAppData%\Programs` |
| `SkipFolderPattern` | Windows/OEM folder regex | Folders excluded from discovery |
| `IgnoreBinaryPattern` | Helper-binary regex | File names excluded from discovery |
| `CustomAllowNames` | Common portable tools | Names trusted without an Authenticode check |

### Automation settings

The `[Automation]` keys are intentionally blank in the shipped `config.ini`. In the interactive TUI, blank values prompt for input when you install or remove a scheduled task. Headless CLI commands use the fallbacks below and accept per-command overrides.

| Key | Blank behavior | CLI fallback | Override |
| :--- | :--- | :--- | :--- |
| `ScheduleTaskName` | Prompt in TUI | `CFA Exclusion Manager Auto-Allow` | `--task-name <name>` |
| `ScheduleFrequency` | Prompt in TUI | `Daily` | `--frequency Daily\|Weekly` |
| `ScheduleTime` | Prompt in TUI | `03:00` | `--time HH:mm` |
| `ScheduleDaysOfWeek` | Prompt for Weekly | `Sunday` | `--days Monday,Wednesday` |

Invalid non-empty automation values produce a parser warning and remain unset, so the TUI prompts or the CLI falls back instead of applying a bad schedule.

## Next steps

- [CLI reference](cli-reference.md) — every flag, action ID, and exit code.
- [Automation & Integrity](automation-and-integrity.md) — scheduled scans, policy reporting, checksum manifests, and import diffs.
- [Troubleshooting](troubleshooting.md) — elevation, Defender, scheduler, and integrity issues.
- [Architecture](../developer/architecture.md) — how the modules fit together.
