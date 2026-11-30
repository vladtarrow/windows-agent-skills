# Contributing

Thanks for helping agents behave on Windows. The most useful contributions are **reproducible Windows failures**: the exact command, the exact output, your Windows version, shell (`$PSVersionTable.PSVersion`, cmd or Git Bash) and locale.

## Ground rules

1. **Every claim is tested or marked.** A gotcha is either measured, with a test in `tests/` that checks it, or marked *Documented*, with a source. Write "Measured" only if you reproduced it.
2. **Scripts run on stock Windows PowerShell 5.1** (no modules, no admin) and on PowerShell 7. Avoid 7-only syntax: `&&`, `||`, `??`, `?.`, ternaries, `-Parallel`, `ConvertFrom-Json -AsHashtable`, `[IO.Path]::GetRelativePath`.
3. **Scripts are ASCII-only.** Windows PowerShell 5.1 reads BOM-less files as ANSI, and some UTF-8 bytes then turn into quote characters. Build non-ASCII text with `[char]0x2713`.
4. **Read-only by default.** Anything that changes the system supports `-WhatIf`, touches only what it is given, and its skill tells the agent to ask the user first.
5. **No network calls and no telemetry** in scripts.
6. **Don't match localized text.** Windows messages depend on the UI language, so match error IDs, exit codes or object properties.
7. `SKILL.md` stays short (under 500 lines; currently under 100) and starts with `name`, then `description` (≤1024 characters, beginning with "Use when"). Details go in `references/`.

## Running the tests

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1
pwsh -NoProfile -File tests/run-tests.ps1 -File encoding      # one test file, PowerShell 7
```

The tests create scratch folders under `%TEMP%\was-tests` and remove them afterwards. The `Add-UserPath` tests write to a scratch registry key, `HKCU\Software\windows-agent-skills-tests`, which they delete. They never touch your real PATH.

## Adding a skill or a gotcha

- A new rule in a `SKILL.md` needs a matching entry in that skill's `references/gotchas.md` (symptom, cause, fix, Measured/Documented).
- A new script needs comment-based help (`.SYNOPSIS`), a mention in its `SKILL.md`, and at least one test that runs it.
- A new row in `skills/windows-shell/references/posix-to-powershell.md` is executed automatically in bash, PowerShell and cmd. Start its note with `Not tested:` only when running it would be harmful (network, killing processes).
- If you have the Claude Code CLI, also run `claude plugin validate .`.

## Commits and pull requests

Use small, focused commits with plain messages (`feat: ...`, `fix: ...`, `docs: ...`, `test: ...`). Note in the pull request which Windows version, shell and locale you tested on.
