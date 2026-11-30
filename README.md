**English** | [简体中文](README.zh-CN.md) | [Español](README.es.md) | [Deutsch](README.de.md) | [Français](README.fr.md) | [Italiano](README.it.md) | [Português](README.pt-BR.md)

# windows-agent-skills

**Make coding agents competent on native Windows.** Six Agent Skills, plus helper scripts that run on the Windows PowerShell 5.1 every Windows 10 and 11 machine already has. They cover the shell, encoding, paths and file locks, dev setup without admin rights, read-only system inspection, and porting repositories to Windows. They work with Claude Code, Codex, Cursor, OpenCode, Gemini CLI and any other agent that reads `SKILL.md`.

[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
[![CI](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml/badge.svg)](https://github.com/vladtarrow/windows-agent-skills/actions/workflows/ci.yml)

![doctor.ps1 output on a Windows 10 machine: execution policy Restricted, code pages 1251/866, bash resolving to WSL, python3 being the Store alias, git autocrlf=true, Node 18 end-of-life](docs/demo-doctor.svg)

*A real run of the read-only `doctor.ps1` on a non-admin Windows 10 22H2 machine with the ru-RU locale (raw text: [docs/demo-doctor.txt](docs/demo-doctor.txt)). Each WARN is a trap an agent falls into on that machine.*

Agents learn mostly from Linux and macOS transcripts, and it shows. They chain commands with `&&` in Windows PowerShell 5.1, call `python3` and get the Microsoft Store stub, crash on `UnicodeEncodeError: 'charmap' codec`, create undeletable files named `nul`, and write npm scripts that only work in Git Bash. On 2026-11-29, GitHub search found 6,470 issues with "Windows" in the title in anthropics/claude-code and 8,517 in openai/codex. Each failure covered here was reproduced on a real Windows machine first, and the fix is a tested rule or script.

## Quick start

Any agent, through the [`skills` CLI](https://github.com/vercel-labs/skills) (needs Node.js 22.20 or later):

```powershell
npx.cmd skills add vladtarrow/windows-agent-skills
```

```bash
npx skills add vladtarrow/windows-agent-skills
```

On Windows, `npx.cmd` also works where the execution policy blocks `npx.ps1`. Add `--skill windows-shell` to install a single skill, or `-g` to install for your user instead of the current project.

Claude Code plugin, inside a Claude Code session:

```text
/plugin marketplace add vladtarrow/windows-agent-skills
/plugin install windows-agent-skills@windows-agent-skills
```

## GitHub Action

Scan a repository for POSIX-only assumptions on every push or pull request. Each finding shows up as an annotation on the file and line:

```yaml
- uses: actions/checkout@v7
- uses: vladtarrow/windows-agent-skills@v0.1.1
  with:
    path: .
    fail-on: error   # none (default), error, warn or info
```

The action runs `Find-PosixAssumptions.ps1` with PowerShell 7 on Ubuntu and Windows runners. It sets the outputs `errors`, `warnings`, `notices` and `total`, and writes a table to the job summary. Use `exclude: fixtures,examples` to skip more folders.

## Features

| Skill | What the agent gets |
|---|---|
| [`windows-shell`](skills/windows-shell/SKILL.md) | Rules for Windows PowerShell 5.1 and 7, cmd.exe and Git Bash: chaining without `&&`, quoting, `$LASTEXITCODE`, stderr, aliases that look like Unix commands, MSYS path conversion. A 70-row bash/PowerShell/cmd translation table in which every cell is executed by the tests. `Invoke-Native.ps1` passes arguments with embedded quotes intact on 5.1. |
| [`windows-encoding`](skills/windows-encoding/SKILL.md) | UTF-8 end to end for the current session, without system changes: console code pages, `$OutputEncoding`, `PYTHONUTF8`, BOMs, and the file defaults of 5.1 cmdlets (ANSI, UTF-16LE, BOM-UTF-8). Scripts to report, detect and convert. |
| [`windows-paths-files`](skills/windows-paths-files/SKILL.md) | Locks ("being used by another process") and which process holds them (Restart Manager, no admin), safe tree deletion (read-only files, junctions, paths over 260 characters, `nul` files), reserved names, case collisions, symlinks without admin. |
| [`windows-dev-setup`](skills/windows-dev-setup/SKILL.md) | A read-only `doctor.ps1`, installs without admin (winget `--scope user`, scoop), PATH edits without `setx` truncation, `py` versus `python3`, venvs without activation, npm `.cmd` shims and `spawn` `ENOENT`/`EINVAL`, execution policy. |
| [`windows-system-readonly`](skills/windows-system-readonly/SKILL.md) | Services, scheduled tasks, event logs (with common event IDs), port owners, installed software (never `Win32_Product`), disks, pending reboots, and a one-command snapshot. Read-only; any change needs the user's approval. |
| [`port-to-windows`](skills/port-to-windows/SKILL.md) | `Find-PosixAssumptions.ps1` scans a repository for things that break on Windows, such as `rm -rf` in npm scripts, `import fcntl`, `new URL(import.meta.url).pathname`, `aux.js`, CRLF `.sh` files and CI without Windows, and gives file:line and a fix for each. Templates for `.gitattributes` and a `windows-latest` CI job. |

![Find-PosixAssumptions.ps1 output: errors for rm -rf, NODE_ENV=production, single quotes and & in npm scripts, aux.md, a:b.md, README.md vs readme.md, CRLF shell script, URL pathname](docs/demo-scan.svg)

*A real scan of a git copy of [tests/fixtures/posix-repo](tests/fixtures/posix-repo), a deliberately non-portable sample, plus a CRLF script, a batch file and index entries that cannot exist on a Windows disk (`docs/aux.md`, `notes/a:b.md`, `readme.md`, a symlink), planted the way `tests/port.Tests.ps1` does: 16 errors, 8 warnings and 4 info findings. The image is an excerpt; the [full output](docs/demo-scan.txt) is in the repository.*

Numbers, all counted in this repository: 6 skills, 17 helper scripts, 63 gotcha entries, and 189 tests. On Windows PowerShell 5.1 on Windows 10, 180 tests pass and 9 are skipped by design (PowerShell 7 or Linux only, or marked not runnable).

## How it works

- Each skill is a folder in the [Agent Skills](https://agentskills.io/specification) format: a short `SKILL.md` with rules (54–95 lines), `references/gotchas.md` with the exact error text, cause, fix and where each case was measured, and `scripts/` with helpers.
- An agent loads only the skill names and descriptions up front. When a task matches, for example a `UnicodeEncodeError` or a request to port a repository, it reads that `SKILL.md`, and it opens the reference file only when it needs the detail.
- The helper scripts are plain PowerShell. They are ASCII-only, because 5.1 misreads BOM-less UTF-8, and they need no modules, no admin rights and no network. They print text for agents and support `-Json` where useful.
- `tests/run-tests.ps1` (plain PowerShell, no Pester) executes every script, every runnable snippet in the skills, every cell of the translation table in bash, PowerShell and cmd, and the stated facts themselves, for example that `setx` truncates to 1024 characters (checked on a throwaway variable). CI runs the suite on Windows PowerShell 5.1 and PowerShell 7 on `windows-latest`, runs the cross-platform tests on Ubuntu, and checks that `npx skills add` discovers all six skills.
- Nothing runs on its own: there are no hooks and no MCP server. The agent decides when to read a skill or run a script.

## Comparison with alternatives

Stars were checked on 2026-11-30. These projects are good at what they do, and some solve a different problem:

| Project | Focus | How this repository differs |
|---|---|---|
| [microsoft/win-dev-skills](https://github.com/microsoft/win-dev-skills) (521★) | Building Windows apps: WinUI 3, packaging with WinApp CLI/MSIX, WinDbg | It teaches agents to build Windows apps; this repository teaches them to work in the Windows shell and toolchain. They complement each other. |
| [Misaka-Mikoto-Tech/agent-skills](https://github.com/Misaka-Mikoto-Tech/agent-skills) (294★) | A personal skill collection that includes `powershell-safe-invocation` for PowerShell 7+ | Here, six Windows skills target the preinstalled Windows PowerShell 5.1 and are tested on 5.1 and 7. |
| [agent-shells/powershell-skills](https://github.com/agent-shells/powershell-skills) (9★) | A PowerShell command-runner skill with an npm installer, a failure corpus and allowlisted read-only cmdlets, tested on 5.1 and 7 | It goes deep on executing PowerShell; this repository adds cmd and Git Bash, encoding, locks and paths, dev setup, system inspection and repository porting. |
| [GuanKr/pwsh-pitfalls](https://github.com/GuanKr/pwsh-pitfalls) (3★) | A knowledge-only skill of PowerShell traps measured on PowerShell 7, deliberately without scripts | This repository ships scripts and tests every snippet, mainly against 5.1. |
| [aryannaio/im-on-windows-agent-skill](https://github.com/aryannaio/im-on-windows-agent-skill) (1★) | One skill plus a Python helper that keeps agents from mixing PowerShell, Bash, WSL and Windows paths | The helpers here need only the PowerShell that ships with Windows, with no Python. |

If you only want PowerShell execution guardrails, agent-shells/powershell-skills is focused and well tested. If you build WinUI apps, use Microsoft's pack.

## FAQ

**Does anything leave my machine?** No. There is no telemetry, and the scripts make no network calls. `doctor.ps1` replaces user names with `<user>` and your profile path with `~`, so its output is safe to paste into an issue.

**Will an agent change my system with this?** The skills tell agents to ask before installing software, changing PATH, execution policy, the registry or global git config, stopping services or processes, or triggering UAC. Most scripts are read-only. The three that write (`Remove-PathSafe.ps1`, `Convert-ToUtf8.ps1`, `Add-UserPath.ps1`) act only on what you pass them and support `-WhatIf`.

**Why Windows PowerShell 5.1 and not PowerShell 7?** 5.1 is on every Windows 10/11 machine and is what most agents' PowerShell tools start (`powershell.exe`). Everything also runs on PowerShell 7, and CI tests both. The skills explain where they differ, for example `&&`, native argument passing and file encodings.

**Do I need admin rights?** No. Everything was developed and tested under a non-admin account.

**Does it replace WSL?** No. When a project really needs Linux, use WSL. These skills make native Windows work when it should.

**Limits.** The scanner uses heuristics, so read each finding before changing code. Error messages differ by Windows language, so the skills match error IDs and exit codes, not text. Local runs covered Windows 10 22H2. CI covers Windows Server through GitHub's `windows-latest` image. Windows 11 has not been tested yet.

## Contributing

Issues with a reproducible Windows failure (the exact command, the exact output, Windows version and shell) are the most useful contribution. To run the tests:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
```

See [CONTRIBUTING.md](CONTRIBUTING.md) for the rules: ASCII-only scripts, 5.1 compatibility, and a test for every claim.

## License

[MIT](LICENSE) © 2026 Vladyslav Tarasenko

## Credits

- The [Agent Skills specification](https://agentskills.io/specification) and the [`skills` CLI](https://github.com/vercel-labs/skills) by Vercel Labs.
- The Claude Code [plugin marketplace format](https://code.claude.com/docs/en/plugins/marketplace-reference.md).
- The projects in the comparison table, especially agent-shells/powershell-skills and GuanKr/pwsh-pitfalls, for showing that agents need Windows-specific guidance.
- Microsoft documentation for PowerShell, Restart Manager and Windows event IDs, and the Node.js and Python docs cited in the gotcha files.
