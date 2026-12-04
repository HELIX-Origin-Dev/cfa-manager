# Troubleshooting

## PowerShell 7 (`pwsh.exe`) not found

`CFAManager.bat` requires PowerShell 7 and refuses to run on Windows PowerShell 5.1. Install it and open a new terminal:

```powershell
winget install --id Microsoft.PowerShell --source winget
```

## UAC prompt is declined

CFA preference reads and writes require Administrator. If UAC is declined:

- Interactive TUI: choose the `ADMIN` action again and approve the prompt. The menu itself does not require elevation.
- CLI: rerun the action and approve the prompt, or launch from an already elevated terminal.
- Preview-only: use `--dry-run` without `--elevate` to avoid the prompt entirely.

## `Get-MpPreference` or Defender cmdlets are unavailable

- Confirm Microsoft Defender is active and not replaced by a third-party antivirus.
- Run elevated; standard users cannot read CFA preferences.
- Confirm the Defender PowerShell module is present: `Get-Command Get-MpPreference`.
- In managed environments, Group Policy may hide or lock these settings.

## Changes fail with Tamper Protection

If Defender reports that the setting is managed or protected, **Tamper Protection** or organizational policy is blocking the change. Disable Tamper Protection in Windows Security (if permitted) or apply the allowlist through your management tooling. Failed writes are counted and logged; the tool reports a warning rather than crashing.

Run **Diagnostics → Policy & Tamper Protection Report** (`--policy-report`) to see whether Group Policy defines CFA, whether Tamper Protection is on, and whether the WinDefend service is running.

## Policy report shows Group Policy is managing CFA

The report reads `HKLM:\SOFTWARE\Policies\Microsoft\Windows Defender\Windows Defender Exploit Guard\Controlled Folder Access`. If that key exists:

- Local `Add-MpPreference` writes may be ignored in favor of the policy.
- Group Policy allowlist entries cannot be removed locally.
- Update the GPO under **Computer Configuration → Administrative Templates → Windows Components → Microsoft Defender Antivirus → Windows Defender Exploit Guard → Controlled Folder Access**, then run `gpupdate /force`.

## Policy report shows Tamper Protection is ON

Tamper Protection prevents local changes to Defender settings, including CFA preferences. Allow the application through Windows Security or your management console, or disable Tamper Protection if your policy permits it. The report marks this as a warning rather than an error because read-only diagnostics still work.

## Scheduled scan does not run

- Run `CFAManager.bat --schedule-status` to confirm the task name and registration state.
- The task name comes from `--task-name`, `ScheduleTaskName`, or the fallback `CFA Exclusion Manager Auto-Allow`. If you installed with a custom name, pass the same `--task-name` to `schedule-remove` and `schedule-status`.
- The task runs as `SYSTEM` with the highest run level and executes a smart scan with `--yes --no-pause`. Confirm `pwsh.exe` is still installed and on the path recorded at registration time.
- Check **Task Scheduler → Task Scheduler Library** for the task, its last run result, and the history tab.
- Reinstall with `CFAManager.bat --schedule-install --yes` after moving or updating the tool, because the task stores the absolute path to `scripts\menu.ps1`.
- `schedule-status` works as a standard user; installing or removing the task requires Administrator.

## `schedule-status` says the task is not registered

Either the task was never installed, it was removed outside the tool, or the task name does not match. Run `--schedule-status --task-name "<name>"` with the expected name. Use `--schedule-install` to create it.

## Import is blocked by a checksum mismatch

Exports write a sidecar `<backup>.json.sha256` manifest. On import, `VerifyBackupChecksums=true` compares the snapshot hash to the manifest:

- **Mismatch or unreadable manifest** — The restore is blocked and exits `1`. The file may have been edited or corrupted. Re-export a fresh snapshot, or restore the original file.
- **Missing manifest** — The import warns, marks the result `(unverified)`, and continues.
- **Verification disabled** — `--no-verify-checksums` or `VerifyBackupChecksums=false` skips the check. Use this only for snapshots you trust.

## Import diff shows entries under "Kept (current)"

Imports only add entries from the snapshot. They never remove current allowlist entries. The `-` rows are informational: those apps stay allowed. Use `remove-app` or `clear-apps` if you want a strict mirror.

`DiffPreviewLimit` (default `20`) controls how many rows are printed. `--diff-limit 0` shows counts only, and `--diff-limit 200` shows up to 200 rows.

## CFA reports `DISABLED` or `AUDIT MODE`

- `DISABLED` — Controlled Folder Access is off; allowlist changes have no protective effect until it is enabled.
- `AUDIT MODE` — CFA logs access attempts but does not block them.
- `ENABLED (Block)` — normal blocking mode.

Change the mode in **Windows Security → Virus & threat protection → Ransomware protection → Manage ransomware protection**.

## Many executables are skipped as unsigned

Only validly signed executables are added automatically. Unsigned or invalidly signed binaries are skipped by design. For known-safe portable tools, add the file name to `CustomAllowNames` in `config.ini` to trust it without an Authenticode check, or use `add-app` to add a single executable manually.

## Smart scan finds nothing

- Confirm `RelativePaths` matches where your applications live.
- Increase `ScanDepth` if apps are nested deeper than the default `3`.
- Set `ScanUserLocalPrograms=true` to include `%LocalAppData%\Programs`.
- Check that `SkipFolderPattern` and `IgnoreBinaryPattern` are not filtering your targets.

## A listed app shows `[MISSING]`

The allowlist entry points to a path that no longer exists, usually after an app moved or was uninstalled. Remove the stale entry with `remove-app` or `clear-apps`.

## Logging seems off

- Logging is enabled by `--log`, the TUI `L` toggle, or `EnableLogging=true` in `config.ini`.
- Use `log-info` (`Diagnostics → Show Log Location & Recent Entries`) to see the active path and tail.
- Daily logs live in `logs\cfa-manager-YYYY-MM-DD.log` and are pruned after `LogRetentionDays` (default `14`).

## Backups are not appearing

- Backups are written to `backups\` beside `CFAManager.bat`.
- A dry-run reports the target path but writes nothing.
- Snapshots older than `BackupRetentionDays` (default `30`) are pruned automatically when exporting to the default location; exports to a custom `--path` are never pruned.

## TUI glyphs look wrong

The launcher switches the console to UTF-8 (`chcp 65001`). Use Windows Terminal for the best box-drawing and ANSI rendering. Setting `NO_COLOR=1` disables ANSI styling for redirected or plain-text output.
