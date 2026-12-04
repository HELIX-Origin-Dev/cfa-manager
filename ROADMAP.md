# Roadmap

Completed and planned milestones for **CFA Exclusion Manager**.

---

## Completed milestones

- [x] **Compact PowerShell 7.x TUI & headless CLI:** Flicker-free navigation (`↑/↓`, `1`–`9` hotkeys, `/` live search, live `D` Dry-Run and `L` Log toggles) plus `--run`, `--search`, `--list`, `--export`, `--import`, `--dry-run`, `--no-pause`, `--log`, `--elevate`.
- [x] **Full CFA allowlist management (4 modules · 11 actions):** Smart scan, targeted scan, manual add, inventory, targeted remove, clear-all, JSON export/import, CFA status, effective configuration, and log diagnostics.
- [x] **Safe dry-run and scoped elevation:** Mutating previews with zero Defender writes; standard-user TUI startup and per-action elevation in both TUI and CLI.
- [x] **Hardened configuration and logging:** Validated `config.ini`, structured warnings, daily diagnostic logs, and backup/log retention.
- [x] **Pester 5 test suite and automation:** Dry-run-safe tests plus CI, release packaging, Pages deployment, issue triage, and PR automation workflows.
- [x] **Scheduled scans (5 modules · 15 actions):** New `Automation` module registers, inspects, and removes a Daily/Weekly Task Scheduler job that runs a smart scan as SYSTEM. Blank `[Automation]` keys prompt in the TUI; CLI uses documented fallbacks plus `--task-name`, `--frequency`, `--time`, and `--days`.
- [x] **Policy-aware reporting:** `policy-report` detects Group Policy CFA settings, Tamper Protection, WinDefend service state, and effective-mode mismatches, with remediation hints.
- [x] **Verified backup manifests:** Exports write `<backup>.json.sha256`; imports verify the checksum by default, block on mismatch, and support `--verify-checksums` / `--no-verify-checksums`.
- [x] **Interactive import diff:** Imports preview add/unchanged/retained entries with `DiffPreviewLimit` and `--diff-limit` before applying changes.

## Future ideas

No additional features are committed yet. Suggestions are welcome through the repository's issue tracker.
