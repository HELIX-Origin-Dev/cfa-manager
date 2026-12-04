# Privacy Policy

**CFA Exclusion Manager** is a 100% local Windows Defender Controlled Folder Access management toolkit.

## Data collection

- **Zero telemetry:** This project does **not** collect, store, transmit, or share any telemetry, analytics, crash reports, usage metrics, or personal information.
- **No accounts or tracking:** No sign-in, license check, or phone-home request is ever performed by this project.

## Local state

- Optional diagnostic logs are written locally to `logs\cfa-manager-YYYY-MM-DD.log` and pruned after `LogRetentionDays` (default `14`).
- JSON backups are written locally to `backups\cfa_backup_YYYY-MM-DD_HH-mm-ss.json` and pruned after `BackupRetentionDays` (default `30`).
- Backup snapshots include the local computer name, allowed application paths, and protected folder paths. They never leave the machine unless you copy them yourself.
- The tool reads executable paths and Authenticode signature metadata from the local filesystem to decide whether an application is safe to allow.

## Network activity

The tool itself performs no outbound network requests. It invokes built-in Microsoft Defender and PowerShell cmdlets, which operate under Windows' own policies. Any network activity performed by Windows Defender is managed by Windows, not by this project.
