# Security Policy

## Supported versions

No public releases have been published yet. The `main` branch is under active development and receives fixes on a best-effort basis.

---

## Security design principles

1. **Least privilege and scoped elevation:**
   - Reading or writing Controlled Folder Access preferences requires Administrator.
   - The interactive TUI starts as a standard user and elevates only actions marked `ADMIN`.
   - CLI actions elevate per action, and dry-runs remain unelevated unless `--elevate` is explicitly requested.
2. **Signature verification before automatic additions:**
   - Smart scans and folder scans add only executables with a valid Authenticode signature.
   - Unsigned or invalidly signed binaries are skipped and counted.
   - `CustomAllowNames` trusts listed file names without a signature check; use it only for known-safe tools.
3. **Explicit confirmation for destructive actions:**
   - `clear-apps` requires typing `YES` interactively unless `--yes` is supplied.
   - `remove-app` and `import-backup` prompt before applying changes unless `--yes` is supplied.
4. **Safe dry-run verification:**
   - Every mutating action honors `--dry-run` with zero Defender writes.
   - Read-only previews degrade gracefully when CFA preferences are unreadable without elevation.
5. **No external downloads:**
   - The tool invokes built-in Windows Defender and PowerShell facilities only. It does not install software or fetch remote payloads.

---

## Reporting a vulnerability

If you discover a security vulnerability:

1. **Do not** open a public GitHub issue with exploit details.
2. Use **GitHub Private Vulnerability Reporting** (repository **Security** tab → **Advisories** → **Report a vulnerability**) if enabled, or contact the repository maintainer directly.
3. Include affected script(s), version/commit hash, reproduction steps, and security impact.

This is a personal hobby project maintained on a best-effort basis. There is no guaranteed response window or timeline — reports will be reviewed and addressed when the maintainer is able.
