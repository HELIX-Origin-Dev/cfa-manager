## Summary

<!-- Briefly describe what this PR changes and why. -->

## Related Issues

<!-- e.g., Closes #123 -->

## Type of Change

- [ ] Bug fix (non-breaking change that fixes an issue)
- [ ] New CFA action or pluggable module (`scripts\catalog.ps1` / `scripts\modules\*.ps1`)
- [ ] CLI flag / `--dry-run` / logging enhancement
- [ ] Refactor / internal cleanup
- [ ] Documentation update (`README.md`, `README.txt`, `docs\`)

## Verification Checklist

- [ ] All `.ps1` files under `scripts\` and `tests\` pass PowerShell 7 AST syntax validation
- [ ] Tested on **PowerShell 7.x (`pwsh`)** on Windows using `--dry-run`
- [ ] All `.bat`, `.ps1`, `.txt`, and `.ini` files use Windows CRLF line endings
- [ ] Markdown files use LF line endings
- [ ] Updated `README.txt` if runtime user-facing behavior changed (for release ZIP packaging)
- [ ] Updated `CHANGELOG.md` under `[Unreleased]`

## Test Notes

<!-- Summarize how you verified the change, including commands and dry-run output. -->
