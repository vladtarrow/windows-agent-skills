# Changelog

## v0.1.0 - 2026-11-30

First release.

- Six Agent Skills for native Windows: `windows-shell`, `windows-encoding`, `windows-paths-files`, `windows-dev-setup`, `windows-system-readonly` and `port-to-windows`. Each has a short `SKILL.md`, a `references/gotchas.md` that marks every entry as measured or documented, and helper scripts.
- 17 helper scripts for stock Windows PowerShell 5.1 (they also run on PowerShell 7). They need no admin rights, make no network calls, and are read-only, except three that write and support `-WhatIf`. Among them:
  - `doctor.ps1` checks the machine.
  - `Find-FileLock.ps1` finds the process holding a file, using Restart Manager.
  - `Remove-PathSafe.ps1` deletes files and folders without the usual Windows failures.
  - `Invoke-Native.ps1` runs native programs and keeps their argument quoting intact.
  - `Find-PosixAssumptions.ps1` scans a repository for Unix-only assumptions.
- A 70-row bash/PowerShell/cmd translation table; the tests execute every cell.
- Installs with `npx skills add vladtarrow/windows-agent-skills`, or as a Claude Code plugin from the same-repo marketplace.
- 187 plain-PowerShell tests. CI runs them on Windows PowerShell 5.1 and PowerShell 7 on `windows-latest`, and on Ubuntu.
- README in seven languages.
