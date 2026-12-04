# CLI Reference

`CFAManager.bat` forwards all arguments to `scripts\menu.ps1` running on PowerShell 7.x (`pwsh.exe`). When any CLI flag is supplied, the interactive menu is skipped.

## Flags

| Flag | Description |
| :--- | :--- |
| *(none)* | Launches the interactive TUI as a standard user; ADMIN actions elevate per action. |
| `--help`, `-h`, `-help`, `/?` | Show CLI usage and examples (exit `0`). |
| `--list`, `-l`, `-list` | List every module, action ID, and `ADMIN` tag (exit `0`). |
| `--search <query>`, `-s`, `--find`, `-search` | Search actions by ID, label, module name, or module ID (exit `0`). |
| `--run <action-id>`, `-r`, `-run`, `-action` | Run one action without the menu. Unknown IDs exit `2`. |
| `--export [path]` | Shorthand for `--run export-backup`; optional JSON output path. |
| `--import [path]` | Shorthand for `--run import-backup`; optional JSON input path. |
| `--policy-report` | Shorthand for `--run policy-report`. |
| `--schedule-status` | Shorthand for `--run schedule-status`. |
| `--schedule-install` | Shorthand for `--run schedule-install`. |
| `--schedule-remove` | Shorthand for `--run schedule-remove`. |
| `--path <path>` | Target path for `scan-path`, `add-app`, `remove-app`, `export-backup`, or `import-backup`. |
| `--dry-run`, `--what-if`, `-dryrun`, `-whatif` | Preview changes without writing Defender preferences. |
| `--no-pause`, `-nopause` | Suppress trailing pause prompts. |
| `--log [path]` | Enable diagnostic logging (default: `logs\cfa-manager-YYYY-MM-DD.log`). |
| `--config <path>` | Use an alternate `config.ini`. |
| `--yes`, `-y`, `-yes` | Skip interactive confirmations. |
| `--elevate`, `-elevate` | Force per-action Administrator elevation, including dry-runs. |
| `--diff-limit <0-200>`, `-difflimit` | Maximum import diff lines (`0` shows summary counts only). |
| `--verify-checksums`, `-verifychecksums` | Force SHA-256 manifest verification for this import. |
| `--no-verify-checksums`, `-noverifychecksums` | Skip SHA-256 manifest verification for this import. |
| `--task-name <name>`, `-taskname` | Override the scheduled task name. |
| `--frequency <Daily\|Weekly>`, `--schedule-frequency` | Override the scheduled scan frequency. |
| `--time <HH:mm>`, `--schedule-time` | Override the 24-hour local start time. |
| `--days <list>`, `--schedule-days`, `--schedule-days-of-week` | Override weekly days (`Monday,Wednesday`). |

`--frequency`, `--time`, `--days`, and `--diff-limit` are validated before any action runs. Invalid values exit `2` with an explanatory message.

## Elevation behavior

- **Interactive TUI** starts as a standard user. Choosing an action marked `ADMIN` requests UAC elevation for that action only; the elevated window pauses so you can read the result before returning to the menu.
- **CLI actions** that require Administrator elevate themselves per action via UAC. Dry-runs skip elevation by default in both modes; pass `--elevate` to read live CFA state during a CLI preview.
- `policy-report`, `schedule-status`, `config-info`, and `log-info` are standard-user friendly. A policy report can still show less live CFA detail when run unelevated.

## Action IDs

| Module | Action IDs |
| :--- | :--- |
| **1. Scan & Allow** | `smart-scan`, `scan-path`, `add-app` |
| **2. Manage Allowlist** | `list-apps`, `remove-app`, `clear-apps` |
| **3. Backup & Restore** | `export-backup`, `import-backup` |
| **4. Diagnostics** | `cfa-status`, `policy-report`, `config-info`, `log-info` |
| **5. Automation** | `schedule-install`, `schedule-remove`, `schedule-status` |

Allowlist and task-management actions (`smart-scan`, `scan-path`, `add-app`, `list-apps`, `remove-app`, `clear-apps`, `export-backup`, `import-backup`, `cfa-status`, `schedule-install`, `schedule-remove`) require Administrator privileges. Diagnostics and schedule status remain available to standard users.

### Action details

| Action | What it does |
| :--- | :--- |
| `smart-scan` | Discover signed executables across local drives and add them to the CFA allowlist. |
| `scan-path` | Discover executables in one folder or a single `.exe` and add signed ones. |
| `add-app` | Add one `.exe` to the allowlist manually. |
| `list-apps` | Show allowed applications with `[OK]` / `[MISSING]` path checks and an optional filter. |
| `remove-app` | Remove a specific allowlist entry by path or leaf name. |
| `clear-apps` | Remove every allowlist entry after a typed `YES` confirmation. |
| `export-backup` | Write the allowlist and protected folders to a JSON snapshot plus a `.sha256` sidecar manifest. |
| `import-backup` | Verify the snapshot manifest, preview an add/unchanged/retained diff, then restore applications. |
| `cfa-status` | Show CFA mode, allowed-app count, and protected folders. |
| `policy-report` | Report Group Policy CFA settings, Tamper Protection, WinDefend service state, and remediation hints. |
| `config-info` | Show the effective configuration and any parser warnings. |
| `log-info` | Show the active log path, size, timestamp, and recent entries. |
| `schedule-install` | Register a Daily/Weekly Task Scheduler job that runs a smart scan as SYSTEM. |
| `schedule-remove` | Unregister the auto-allow task. |
| `schedule-status` | Show the resolved schedule plan, task state, and last/next run. |

## Scheduled scans

`schedule-install` resolves its settings in this order:

1. CLI flags (`--task-name`, `--frequency`, `--time`, `--days`).
2. Non-blank `[Automation]` values in `config.ini`.
3. Documented fallbacks: `CFA Exclusion Manager Auto-Allow`, `Daily`, `03:00`, `Sunday`.

In the TUI, blank values prompt for input instead of silently using the fallback. `--dry-run` prints the resolved plan and never registers or removes a task. `--yes` skips the confirmation prompt. Registration requires Administrator; `schedule-status` does not.

The registered task runs:

```text
pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "<root>\scripts\menu.ps1" -BaseDir "<root>" --run smart-scan --yes --no-pause
```

It runs as `SYSTEM` with the highest run level, starts when available, and does not stop on battery power.

## Exit codes

| Code | Meaning |
| :--- | :--- |
| `0` | Success (including previews that report warnings). |
| `1` | The action failed, integrity verification blocked the import, or elevation was declined/failed. |
| `2` | Invalid CLI argument or unknown action ID. |

## Examples

```bat
CFAManager.bat --list
CFAManager.bat --search backup
CFAManager.bat --search schedule
CFAManager.bat --run cfa-status
CFAManager.bat --run config-info
CFAManager.bat --run smart-scan --dry-run
CFAManager.bat --run scan-path --path "D:\Games\MyGame" --dry-run
CFAManager.bat --run add-app --path "C:\Tools\sample.exe" --yes
CFAManager.bat --run list-apps --no-pause
CFAManager.bat --policy-report
CFAManager.bat --schedule-status
CFAManager.bat --schedule-install --frequency Weekly --time 03:30 --days Saturday,Sunday --dry-run
CFAManager.bat --schedule-install --yes
CFAManager.bat --schedule-remove --task-name "CFA Exclusion Manager Auto-Allow" --yes
CFAManager.bat --export
CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --yes
CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --diff-limit 40 --yes
CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --no-verify-checksums --yes
CFAManager.bat --run smart-scan --log --no-pause
CFAManager.bat --run config-info --config "D:\Alt\config.ini"
```

## Backups and integrity

Automatic exports are written to `backups\cfa_backup_YYYY-MM-DD_HH-mm-ss.json` and pruned after `BackupRetentionDays` (default `30`, `0` disables pruning). Snapshot contents:

```json
{
  "ExportedAt": "2026-12-03T12:00:00.0000000+00:00",
  "ComputerName": "WORKSTATION",
  "AllowedApps": ["C:\\Tools\\sample.exe"],
  "ProtectedFolders": ["C:\\Users\\me\\Documents"]
}
```

Each export also writes `<backup>.json.sha256` in the same folder:

```text
<lowercase-sha256>  cfa_backup_2026-12-03_12-00-00.json
```

`import-backup` accepts that object form or a plain JSON array of application paths. With `VerifyBackupChecksums=true` (default):

- **Valid manifest** — Import continues and reports the verified hash.
- **Missing manifest** — Import warns, marks the result `(unverified)`, and continues.
- **Mismatch or unreadable manifest** — Import blocks, prints the expected and actual hashes, and exits `1`.

Use `--no-verify-checksums` only for snapshots you trust, or `--verify-checksums` to force verification when the config disables it.

## Import diff preview

Before applying an import, the tool compares the snapshot with the live allowlist (case-insensitive):

- **`+` To add** — Incoming entries missing from the current allowlist.
- **`=` Already allowed** — Incoming entries that are already present.
- **`-` Kept (current)** — Current entries not present in the snapshot. Imports never remove these; use `remove-app` or `clear-apps` explicitly.

`DiffPreviewLimit` (default `20`) caps the number of per-entry lines, and `--diff-limit` overrides it for one command. A limit of `0` prints only the summary counts. Dry-runs show the same diff and write nothing. Without elevation, Defender may hide the live allowlist; the preview warns and assumes an empty current allowlist. Use `--elevate` for an accurate comparison.
