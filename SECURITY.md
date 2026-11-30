# Security

## What this project does on your machine

- **Skills** are Markdown instructions. An agent reads them; they execute nothing by themselves. There are no hooks, no MCP server and no background processes.
- **Helper scripts** run only when an agent or a person starts them. They make **no network calls** and send no telemetry.
- Most scripts are **read-only**: `Get-*`, `Find-*`, `Test-*`, `doctor.ps1` and `Find-PosixAssumptions.ps1`. They read files, the registry, event logs and process lists through standard Windows APIs, without admin rights.
- Three scripts **write**, only to what they are given, and support `-WhatIf`:
  - `Remove-PathSafe.ps1` deletes the paths you pass. It refuses drive roots, anything inside or above the Windows, Program Files and ProgramData folders, the profile folder and any folder above it (such as `C:\Users`), and the current location. 8.3 aliases such as `C:\PROGRA~1` are expanded first.
  - `Convert-ToUtf8.ps1` rewrites the files you pass, and skips binary files.
  - `Add-UserPath.ps1` edits the current user's `PATH` (HKCU only, never the machine PATH).
- `Enable-Utf8Session.ps1` changes encoding settings of the current PowerShell process and the code page of its console window (which stays 65001 until the window closes or `chcp` changes it). No system settings.
- The skills tell agents to ask the user before installing software, changing PATH, execution policy, the registry or global git config, stopping services or processes, or triggering UAC.

## Privacy

`doctor.ps1` replaces user names in paths with `<user>` and the profile folder with `~` unless you pass `-NoRedact`. `Find-PosixAssumptions.ps1` prints only the scanned folder's name. Scheduled task names can contain account SIDs; review the output before you share it.

## Reporting a vulnerability

Please use GitHub's private vulnerability reporting on this repository (Security tab, then "Report a vulnerability"), not a public issue. Include the script, the command line and what happens. Expect a first reply within a week.
