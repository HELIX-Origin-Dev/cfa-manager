# Automation & Integrity

CFA Exclusion Manager goes beyond one-off allowlist edits with four operational features:

| Feature | Entry point | Purpose |
| :--- | :--- | :--- |
| Scheduled scans | `Automation` module · `--schedule-install` | Refresh the allowlist on a Daily/Weekly Task Scheduler plan. |
| Policy-aware reporting | `Diagnostics` module · `--policy-report` | Explain Group Policy, Tamper Protection, and WinDefend blockers. |
| Verified backup manifests | `export-backup` / `import-backup` | Detect modified or corrupted JSON snapshots with SHA-256. |
| Interactive import diff | `import-backup` | Preview add/unchanged/retained entries before restoring. |

## Scheduled scans

`schedule-install` registers a Windows Task Scheduler job that runs a smart scan with the tool's own non-interactive CLI. The task:

- Runs as `SYSTEM` with the highest run level.
- Uses a Daily or Weekly trigger at a 24-hour local time.
- Starts when available and does not stop on battery power.
- Ignores a new instance if the previous scan is still running.
- Executes `pwsh.exe -NoProfile -ExecutionPolicy Bypass -File "<root>\scripts\menu.ps1" -BaseDir "<root>" --run smart-scan --yes --no-pause`.

### Resolution order

Settings resolve in this order:

1. CLI flags: `--task-name`, `--frequency`, `--time`, `--days`.
2. Non-blank `[Automation]` values in `config.ini`.
3. Documented fallbacks.

| Setting | Config key | CLI flag | Fallback |
| :--- | :--- | :--- | :--- |
| Task name | `ScheduleTaskName` | `--task-name` | `CFA Exclusion Manager Auto-Allow` |
| Frequency | `ScheduleFrequency` | `--frequency` | `Daily` |
| Start time | `ScheduleTime` | `--time` | `03:00` |
| Weekly days | `ScheduleDaysOfWeek` | `--days` | `Sunday` |

The shipped `config.ini` leaves every `[Automation]` value blank. In the interactive TUI, blank values prompt for input. Headless CLI commands never prompt for schedule settings; they use the fallbacks unless you pass a flag. Invalid non-empty config values warn and remain unset.

### Commands

```bat
:: Inspect the resolved plan without touching Task Scheduler
CFAManager.bat --schedule-install --frequency Weekly --time 03:30 --days Saturday,Sunday --dry-run

:: Register the task (prompts unless --yes)
CFAManager.bat --schedule-install --yes

:: Check registration, state, and last/next run
CFAManager.bat --schedule-status

:: Remove a task with a custom name
CFAManager.bat --schedule-remove --task-name "Nightly CFA Allowlist" --yes
```

`schedule-status` is standard-user friendly. Installing or removing the task requires Administrator. `--dry-run` prints the plan and never registers or unregisters anything.

> Moving or renaming the extracted tool folder breaks the stored path. Re-run `schedule-install` after moving it.

## Policy-aware reporting

`policy-report` is a read-only diagnostic that explains why a CFA change may be ignored or blocked. It reports:

- Whether the CFA Group Policy registry key is present.
- The policy CFA mode, allowlist count, and protected-folder count.
- Tamper Protection state from `Get-MpComputerStatus`.
- The `WinDefend` service state.
- The effective local CFA mode and allowlist when readable.

Remediation hints appear for policy-managed CFA, a policy/local mode mismatch, Tamper Protection, policy-supplied allowlist entries, an unreadable live state without elevation, and a stopped Defender service.

```bat
CFAManager.bat --policy-report
```

The report runs as a standard user, but live CFA preferences may require elevation. Use `--elevate` if you need the full effective-state comparison.

Related Microsoft documentation:

- [Controlled Folder Access](https://learn.microsoft.com/defender-endpoint/enable-controlled-folders)
- [Tamper protection for Microsoft Defender](https://learn.microsoft.com/defender-endpoint/prevent-changes-to-security-settings-with-tamper-protection)
- [Task Scheduler](https://learn.microsoft.com/windows/win32/taskschd/task-scheduler-start-page)

## Verified backup manifests

Every export writes the JSON snapshot plus a sidecar manifest:

```text
backups\
├── cfa_backup_2026-12-03_12-00-00.json
└── cfa_backup_2026-12-03_12-00-00.json.sha256
```

The manifest uses the common checksum format:

```text
<lowercase-sha256>  cfa_backup_2026-12-03_12-00-00.json
```

On import, `VerifyBackupChecksums=true` (default) controls behavior:

| Manifest state | Result |
| :--- | :--- |
| Valid | Import continues; the verified hash prefix is printed. |
| Missing | Warning; import continues and the result is marked `(unverified)`. |
| Mismatch | Import blocks, prints expected/actual hashes, and exits `1`. |
| Unreadable | Import blocks with the read error and exits `1`. |

Override per command:

```bat
CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --verify-checksums --yes
CFAManager.bat --import backups\cfa_backup_2026-12-03_12-00-00.json --no-verify-checksums --yes
```

A SHA-256 manifest detects accidental corruption and casual modification. It is **not** a digital signature or proof of authorship; anyone who can rewrite the snapshot can also rewrite the manifest. Treat snapshots from untrusted sources as untrusted.

## Interactive import diff

Before restoring, the tool compares the incoming snapshot with the live allowlist using case-insensitive path matching:

| Marker | Meaning | Effect on import |
| :--- | :--- | :--- |
| `+` | Incoming entry is not currently allowed | Added |
| `=` | Incoming entry is already allowed | Skipped |
| `-` | Current entry is absent from the snapshot | Kept (never removed) |

The preview prints summary counts and then per-entry lines. `DiffPreviewLimit` (default `20`) caps the row count:

- `DiffPreviewLimit=0` prints only summary counts.
- `--diff-limit <0-200>` overrides the config for one command.
- Values outside `0`–`200` are rejected before the action runs.

Dry-runs show the same diff and write nothing. The final confirmation prompt marks a missing-manifest import as `UNVERIFIED`. Imports are additive by design; use `remove-app` or `clear-apps` for removals.

## Configuration summary

| Key | Default | Purpose |
| :--- | :--- | :--- |
| `VerifyBackupChecksums` | `true` | Verify a snapshot manifest before import |
| `DiffPreviewLimit` | `20` | Import diff rows (`0` = counts only) |
| `ScheduleTaskName` | *(blank)* | Task name; TUI prompts, CLI falls back |
| `ScheduleFrequency` | *(blank)* | `Daily` or `Weekly`; TUI prompts, CLI falls back |
| `ScheduleTime` | *(blank)* | 24-hour `HH:mm`; TUI prompts, CLI falls back |
| `ScheduleDaysOfWeek` | *(blank)* | Comma-separated weekly days; TUI prompts for Weekly |
