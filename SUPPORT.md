# Support

> **Maintainer note:** This is a personal hobby project maintained on a best-effort basis with no guaranteed response timeframe. Issues and pull requests will be reviewed and addressed when the maintainer is able.

## Where to ask

| Need | Use |
|---|---|
| Reproducible defect | Bug report issue form |
| Proposed action, pluggable module, or enhancement | Feature request issue form |
| Usage question | Discussions or a clearly titled issue after checking the docs |
| Security vulnerability | Follow [SECURITY.md](SECURITY.md); do not open a public issue |

## Before opening an issue

Read:

- [Getting Started](docs/user/getting-started.md)
- [CLI Reference](docs/user/cli-reference.md)
- [Troubleshooting](docs/user/troubleshooting.md)

## Information to include

- your PowerShell 7 version (`$PSVersionTable.PSVersion`) and Windows build/architecture (`x64` / `ARM64`);
- the exact command (`CFAManager.bat --run ...`) or interactive menu option you selected;
- whether the session was elevated and whether you used `--dry-run`;
- expected versus actual behavior;
- relevant `--log` or console output (with any personal usernames or private local paths removed).

Never include secret values, auth tokens, credentials, or passwords.
