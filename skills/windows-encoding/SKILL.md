---
name: windows-encoding
description: "Use when text breaks on Windows: Python UnicodeEncodeError 'charmap' codec can't encode character, ? or mojibake such as вњ“ or РџСЂРёРІРµС‚ in captured output, non-ASCII text piped into a program arriving as ??????, files that PowerShell 5.1 wrote as UTF-16 or ANSI, a BOM that breaks JSON.parse, a .ps1 that fails to parse because of non-ASCII text, or git showing \\320\\237 escapes in file names. Makes PowerShell, cmd, Python, Node, git and files UTF-8 end to end for the current session and its console, without changing system settings."
license: MIT
---

# UTF-8 end to end on Windows

Windows runs three encodings at once:

- the **ANSI code page** (ACP), used by legacy APIs and as many tools' default for files: 1252 in Western Europe and the US, 1251 for Cyrillic, 936 for Chinese;
- the **OEM code page**, used by consoles: 437, 850, 866 and others;
- **UTF-16**, used by the Win32 "W" APIs.

PowerShell adds three settings of its own. `[Console]::OutputEncoding` decides how it decodes a program's output. `$OutputEncoding` decides what it sends into a program's stdin, and in 5.1 it is `us-ascii`. Each file cmdlet also has its own default. Text breaks wherever two of these disagree.

## Quick fix for this session

Dot-source this before running Python, Node or other tools whose output you capture. It changes only this PowerShell process and the console window it runs in (the console code page stays 65001 until that window closes or `chcp` changes it):

```powershell
. <this-skill>/scripts/Enable-Utf8Session.ps1
```

It sets the console input and output code pages to 65001, `$OutputEncoding` to UTF-8 without BOM, and `PYTHONUTF8=1` and `PYTHONIOENCODING=utf-8`. `-FileDefaults` also makes the file cmdlets write UTF-8. To see what is wrong first, run `& <this-skill>/scripts/Get-EncodingReport.ps1`.

## Rules

1. **Never rely on Windows PowerShell 5.1 file defaults.** `Set-Content`/`Add-Content` write the ANSI code page and turn unmappable characters into `?`. `Out-File`, `>` and `Tee-Object` write UTF-16LE. `-Encoding UTF8` writes a BOM. For UTF-8 without a BOM:
   ```powershell
   $full = Join-Path (Get-Location) 'out.txt'
   [IO.File]::WriteAllText($full, "caf$([char]0xE9)`n", (New-Object System.Text.UTF8Encoding $false))
   ```
   PowerShell 7 writes UTF-8 without BOM by default.
2. **Read with an explicit encoding.** 5.1 reads BOM-less files as ANSI. Use `Get-Content -Encoding UTF8 file` or `[IO.File]::ReadAllText($full)` (UTF-8 by default).
3. **Python:** run `python -X utf8 ...` or set `$env:PYTHONUTF8 = '1'`. In code, always use `open(p, encoding='utf-8')`. For subprocesses use `subprocess.run(cmd, capture_output=True, encoding='utf-8', errors='replace')`: `text=True` decodes with the ANSI code page, which turned `✓` into `вњ“` in testing.
4. **Node:** use `fs.readFileSync(p, 'utf8')`. Windows console tools write in the OEM code page, so decode their output with `new TextDecoder('ibm866')` (or `'ibm437'`, `'windows-1251'`, and so on), or run them after `chcp 65001`. Strip a BOM before `JSON.parse`: it throws `Unexpected token` on `﻿`.
5. **cmd and batch files:** put `chcp 65001 >nul` at the top of the batch file. Keep `.bat` and `.cmd` files ASCII.
6. **PowerShell scripts:** keep `.ps1` files ASCII. If they must contain non-ASCII text, save them as UTF-8 **with** BOM. 5.1 reads BOM-less scripts as ANSI, and some UTF-8 bytes then decode as curly quotes, which PowerShell treats as real quotes. `"x ✓"` and `'Привет'` both failed to parse with `The string is missing the terminator`.
7. **git:** `git config --global core.quotepath false` makes non-ASCII file names readable instead of `\321\204...`. Pass commit messages with non-ASCII text through a UTF-8 file: `git commit -F msg.txt`. Changing global git config is the user's call; ask first.
8. **Files for other programs.** Write JSON, YAML, TOML, `.env` and shell scripts as UTF-8 without BOM. A CSV meant to be opened in Excel needs a BOM, because Excel uses the BOM to detect UTF-8.
9. **Don't change system settings.** The "Beta: Use Unicode UTF-8 for worldwide language support" checkbox, the system locale and registry code pages need admin rights and a reboot, and they can break older programs. Mention them; the user decides.
10. **Convert, don't guess.** `scripts/Get-FileEncoding.ps1` shows a file's BOM, UTF-8 validity and line endings. `scripts/Convert-ToUtf8.ps1 -Path f -From 1251 -WhatIf` shows the conversion, and without `-WhatIf` performs it.

## Scripts

All run on Windows PowerShell 5.1 and PowerShell 7.

- `scripts/Get-EncodingReport.ps1 [-Json] [-NoProbe]`: read-only. Shows code pages, console and `$OutputEncoding`, cmdlet defaults, Python's captured-output and file encodings, and git `core.quotepath`, each with OK/FIX and the fix.
- `scripts/Enable-Utf8Session.ps1 [-FileDefaults] [-Quiet]`: dot-source it. Process-only UTF-8 setup.
- `scripts/Get-FileEncoding.ps1 -Path <files or dirs> [-Recurse] [-Include *.py]`: read-only. Reports encoding, BOM and line endings per file.
- `scripts/Convert-ToUtf8.ps1 -Path <files> [-From 1251] [-Bom] [-LineEnding LF|CRLF|Keep] [-WhatIf]`: converts to UTF-8 and skips binary files.

## More

[references/gotchas.md](references/gotchas.md) has each failure with its exact symptom, cause, fix and measurement. One of them: in Windows PowerShell 5.1, a redirected stdin starts with a UTF-8 BOM when the console code page is 65001.
