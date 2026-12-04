# CFA Exclusion Manager

**CFA Exclusion Manager** is a portable **PowerShell 7.x** CLI and interactive terminal UI for managing **Windows Defender Controlled Folder Access (CFA)** allowed applications. It discovers signed executables, keeps the CFA allowlist clean, backs exclusions up as JSON, and exposes every operation through both a keyboard-driven TUI and headless CLI flags.

![CFA Exclusion Manager interactive terminal UI](images/tui-preview.png)

## Two synchronized modes

1. **Interactive Terminal UI** — Run `CFAManager.bat` for a compact, flicker-free, keyboard-driven menu (`↑`/`↓`, `1`–`9` hotkeys, `/` live search, `D` Dry-Run toggle, `L` Log toggle, status toasts). The menu starts as a standard user and requests UAC only for actions marked `ADMIN`.
2. **Headless CLI** — Run `CFAManager.bat --run <action-id>`, `--search <query>`, `--list`, `--export`, `--import`, `--policy-report`, `--schedule-install`, `--dry-run`, and more. Only actions that touch Defender preferences or scheduled tasks request per-action elevation.

## What it does

- **Smart scan** local drives for executables under standard program roots, verify Authenticode signatures, and add signed apps to the CFA allowlist.
- **Targeted scan** of a specific folder or single `.exe`.
- **Manual add**, **remove**, and **clear** operations for the CFA allowlist.
- **Export and import** the allowlist and protected-folder list as SHA-256-verified JSON snapshots, with an add/unchanged/retained diff before restoring.
- **Schedule** Daily or Weekly smart scans through Windows Task Scheduler, running as SYSTEM for unattended refreshes.
- **Diagnostics** for CFA mode, protected folders, policy and Tamper Protection blockers, effective configuration, and the current diagnostic log.

## Quick navigation

- **New to the tool?** Start with [Getting started](user/getting-started.md).
- **Automating maintenance?** See the [CLI reference](user/cli-reference.md) and [Automation & integrity](user/automation-and-integrity.md).
- **Having an issue?** Check [Troubleshooting](user/troubleshooting.md).
- **Contributing or adding actions?** Review [Architecture](developer/architecture.md) and [Extending modules & actions](developer/extending.md).
