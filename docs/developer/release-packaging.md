# Release Packaging

Standalone release archives are built by `.github\workflows\release.yml` when a semantic version tag (`v*.*.*`) is pushed, or manually through `workflow_dispatch` (which defaults to `dry_run: true`).

## Strict runtime allowlist

Release archives (`cfa-manager-<tag>.zip`) ship **only** runtime files plus the plain-text release guide:

- `README.txt`
- `CFAManager.bat`
- `config.ini`
- `scripts\` (PowerShell 7 scripts, helper Batch files, and `scripts\modules\*.ps1`)

Repository-only files (`.md`, `docs\`, `.github\`, `book\`, `tests\`, `logs\`, `backups\`, `LICENSE`, `book.toml`) are audited and excluded from the ZIP archive.

## Artifacts

- `cfa-manager-<tag>.zip`
- `cfa-manager-<tag>.zip.sha256`
- Generated release notes sourced from `CHANGELOG.md`

## Local packaging check

Replicate the staging step to inspect what would ship:

```powershell
$stage = Join-Path $env:TEMP 'cfa-stage'
if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
New-Item -ItemType Directory -Path $stage | Out-Null
Copy-Item README.txt, CFAManager.bat, config.ini -Destination $stage
Copy-Item scripts -Destination $stage -Recurse
Get-ChildItem $stage -Recurse -File | ForEach-Object {
    $_.FullName.Substring($stage.Length + 1)
}
```

## Versioning

- Follow [Semantic Versioning](https://semver.org/).
- Record user-facing changes in `CHANGELOG.md` under `[Unreleased]` before tagging.
- The release workflow reuses the matching `## [x.y.z]` changelog section for release notes, falling back to `[Unreleased]`.

## Publishing checklist

1. Update `CHANGELOG.md` and `README.txt`.
2. Confirm `CFAManager.bat --list`, `--help`, and a `--dry-run` action succeed.
3. Confirm the Pester suite passes.
4. Tag `vX.Y.Z` and push the tag.
5. Verify the ZIP contains only `README.txt`, `CFAManager.bat`, `config.ini`, and `scripts\`.
