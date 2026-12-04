# Changelog

All notable changes to **CFA Exclusion Manager** will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

No public releases have been published yet; all current work is tracked under **Unreleased**.

---

## [Unreleased]

### Added
- (nothing yet)

## [0.1.0] - 2026-12-03
- **Compact PowerShell 7.x TUI & headless CLI:** Single-source-of-truth catalog (`scripts\catalog.ps1`) powering a flicker-free keyboard-driven TUI (`↑/↓` navigation, `1`–`9` hotkeys, `/` live search, live `D` Dry-Run and `L` Log toggles, status toasts) and headless CLI flags.
- **CFA management suite (5 modules · 15 actions):**
  - *Scan & Allow:* multi-drive smart scan with Authenticode verification, targeted folder/`.exe` scan, and manual executable add.
  - *Manage Allowlist:* inventory with `[OK]` / `[MISSING]` path checks, targeted remove, and guarded clear-all.
  - *Backup & Restore:* JSON export/import of allowed applications and protected folders with automatic retention.
  - *Diagnostics:* CFA mode and protected folders, policy/Tamper Protection reporting, effective configuration, and log inspection.
  - *Automation:* install, inspect, and remove a Daily/Weekly smart-scan task.
- **Scheduled scans:** `schedule-install`, `schedule-remove`, and `schedule-status` manage a Windows Task Scheduler job that runs a smart scan as SYSTEM with highest privileges.
- **Blank-config prompting with CLI overrides:** `[Automation]` keys ship blank so the TUI prompts for unset values. Headless CLI uses documented fallbacks and accepts `--task-name`, `--frequency`, `--time`, and `--days`.
- **Policy-aware reporting:** `policy-report` (and `--policy-report`) reports CFA Group Policy settings, Tamper Protection, WinDefend service state, effective-mode mismatches, and remediation hints as a standard-user action.
- **Verified backup manifests:** Exports write `<backup>.json.sha256`. Imports verify the SHA-256 manifest by default, warn and continue when it is missing, and block on mismatch or unreadable manifests. `VerifyBackupChecksums`, `--verify-checksums`, and `--no-verify-checksums` control the behavior.
- **Interactive import diff:** Imports preview `+` add, `=` unchanged, and `-` retained entries before applying changes. `DiffPreviewLimit` and `--diff-limit` cap the preview; imports remain additive and never remove current entries.
- **Safe `--dry-run` mode & scoped elevation:** Every mutating action previews without Defender writes. TUI and CLI elevate only actions that require Administrator, with dry-runs staying unelevated unless `--elevate` is supplied.
- **Hardened configuration parser:** Bounded integers, validated regexes, comma-separated lists, safe fallbacks, and a surfaced `Warnings` collection.
- **Optional daily logging:** `logs\cfa-manager-YYYY-MM-DD.log` with `SESSION START`/`SESSION END` framing and 14-day pruning, enabled by `--log`, the `L` toggle, or `EnableLogging` in `config.ini`.
- **Performance and reliability improvements:** Custom allowlist names skip Authenticode, progress redraws are throttled, each scan reads CFA status once, and actions return structured result objects for consistent toasts.
- **Pester 5+ test suite, CI/release/Pages workflows, governance files, and mdBook documentation** under `tests\`, `.github\`, and `docs\`.
- **Documentation:** Added [Automation & integrity](docs/user/automation-and-integrity.md) and comprehensive user/developer guides for the full feature set.

### Changed
- The interactive TUI starts as a standard user instead of elevating the whole session. Only actions marked `ADMIN` request UAC, using the same per-action elevated dispatcher as the CLI; dry-runs remain in the original window.
- Diagnostics module hotkeys were renumbered to include the policy report, and the catalog now exposes five built-in modules and fifteen actions.

### Fixed
- The TUI header no longer shifts sideways after the terminal window is resized. Frames are anchored at the top-left with the console cursor API instead of a raw ANSI clear, so the first line cannot inherit a stale column.
- The TUI detects window resizes while waiting for input and repaints immediately at the new width.
- The configuration parser reports out-of-range integer warnings instead of silently clamping, because an empty warning list was being treated as false.
- Defender's unelevated `N/A:` allowlist placeholders are no longer treated as real exclusion paths. Allowlist-dependent actions request elevation, and unelevated import previews warn that the diff assumes an empty current allowlist.
- `clear-apps --dry-run` now reports `DryRun = true` even when the allowlist is already empty.

### Security
- Least-privilege execution by default; UAC elevation is requested only for actions that touch Defender preferences or scheduled tasks.
- Authenticode verification protects automatic allowlist additions; unsigned binaries are skipped and counted.
- `clear-apps` requires a typed `YES` confirmation unless `--yes` is explicitly supplied.
- Dry-run mode never writes Defender preferences.
- SHA-256 sidecar manifests detect modified or corrupted snapshots before import.

[Unreleased]: https://github.com/HELIX-Origin-Dev/cfa-manager/compare/v0.1.0...HEAD
[0.1.0]: https://github.com/HELIX-Origin-Dev/cfa-manager/commits/v0.1.0
