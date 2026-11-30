# windows-encoding gotchas

Entries marked **Measured** were reproduced on Windows 10 22H2 with Windows PowerShell 5.1.19041, ANSI code page 1251 and OEM code page 866 (ru-RU), Python 3.12 and Node 18.18. Western systems (1252/437) and Chinese systems (936) fail the same way, with different garbage. Entries marked **Documented** come from vendor documentation.

## Python

### `UnicodeEncodeError: 'charmap' codec can't encode character`
- **Symptom:** `python -c "print('✓')"` with stdout redirected (as every agent does) fails with `UnicodeEncodeError: 'charmap' codec can't encode character '✓' in position 0: character maps to <undefined>`. (Measured: `sys.stdout.encoding` was `cp1251` when piped.)
- **Cause:** when stdout is not a console, Python encodes with the ANSI code page.
- **Fix:** `$env:PYTHONUTF8 = '1'` (UTF-8 mode: stdout, stdin, `open()` and `os` APIs all use UTF-8), or `python -X utf8`, or `$env:PYTHONIOENCODING = 'utf-8'` for the streams only. Measured: with `PYTHONUTF8=1` the same print works.

### `open()` without `encoding=` uses the ANSI code page
- **Symptom:** a UTF-8 file reads as mojibake, or writing raises `UnicodeEncodeError`. (Measured: `locale.getpreferredencoding(False)` is `cp1251`.)
- **Fix:** always `open(path, encoding='utf-8')`, and `Path.read_text(encoding='utf-8')`. **Documented:** PEP 686 makes UTF-8 mode the default starting with Python 3.15.

### `subprocess.run(..., text=True)` decodes child output with the ANSI code page
- **Symptom:** a child that prints UTF-8 `✓` comes back as `вњ“`. (Measured)
- **Fix:** `subprocess.run(cmd, capture_output=True, encoding='utf-8', errors='replace')`. Use the child's real encoding: Windows console tools often write the OEM code page (`encoding='cp866'`, `'cp437'`, ...).

## PowerShell 5.1

### Text piped into a program becomes `??????`
- **Symptom:** `'Привет' | python -X utf8 -c "import sys; print(repr(sys.stdin.read()))"` prints `'??????'`. (Measured)
- **Cause:** `$OutputEncoding` is `us-ascii` by default in Windows PowerShell 5.1.
- **Fix:** `$OutputEncoding = New-Object System.Text.UTF8Encoding $false`, or dot-source `Enable-Utf8Session.ps1`.

### Captured native output is mojibake
- **Symptom:** `$o = node -e "process.stdout.write('✓')"` gives three garbage characters (`тЬУ`) instead of `✓` when the console code page is 866. (Measured)
- **Cause:** PowerShell decodes native output with `[Console]::OutputEncoding`, the OEM code page by default.
- **Fix:** `[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false` before the call, for programs that write UTF-8. For tools that write the OEM code page (most built-in Windows tools), keep the OEM code page, or decode bytes yourself with `scripts/Invoke-Native.ps1 -Encoding 866`. (Measured: after switching to UTF-8, the same call returns U+2713.)

### File cmdlets write three different encodings
- **Measured** defaults in a plain `powershell -NoProfile`:
  - `Set-Content` writes the ANSI code page. `Привет ✓` became bytes `CF F0 E8 E2 E5 F2 20 3F`: the `✓` turned into `?` and was lost.
  - `Out-File`, `>` and `Tee-Object` write UTF-16LE with BOM (`FF FE 61 00 ...`).
  - `-Encoding UTF8` writes UTF-8 with BOM (`EF BB BF ...`). 5.1 has no BOM-less UTF-8 option on cmdlets.
- **Fix:** `[IO.File]::WriteAllText($fullPath, $text, (New-Object System.Text.UTF8Encoding $false))`. Pass a full path, because .NET ignores `Set-Location`. In PowerShell 7 the default is `utf8NoBOM` (Documented).

### `Get-Content` misreads BOM-less UTF-8
- **Symptom:** `Привет ✓` reads as `РџСЂРёРІРµС‚ вњ“`. (Measured)
- **Fix:** `Get-Content -Encoding UTF8 file`.

### A `.ps1` with non-ASCII text fails to parse
- **Symptom:** a UTF-8 script without BOM containing `Write-Output 'Привет ✓'` or `Write-Output "x ✓"` fails with `The string is missing the terminator` (`TerminatorExpectedAtEndOfString`). A single-quoted `'x ✓'` parses, but prints mojibake. (Measured)
- **Cause:** 5.1 reads BOM-less scripts as ANSI. Decoded as cp1251 or cp1252, some UTF-8 bytes become curly quotes, and PowerShell accepts curly quotes as string delimiters. `т` is `D1 82`, and `0x82` becomes `‚`, a single quote to PowerShell. `✓` is `E2 9C 93`, and `0x93` becomes `“`, a double quote. Either one ends the string early.
- **Fix:** keep scripts ASCII (build characters with `[char]0x2713`), or save them as UTF-8 with BOM. (Measured: the BOM version parses and prints U+2713.)

### A redirected stdin starts with a BOM
- **Symptom:** a child started through `System.Diagnostics.Process` with `RedirectStandardInput` reads `﻿` before your text, and cmd.exe reports a command named `﻿powershell` as not found. (Measured in 5.1 with console code page 65001.)
- **Cause:** .NET Framework creates the stdin writer with `Console.InputEncoding` and writes its preamble immediately.
- **Fix:** while starting the process, set `[Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false`, which has no preamble. `Invoke-Native.ps1` does this. PowerShell 7 (.NET) strips the preamble itself (Documented in .NET source).

## Node.js

### `JSON.parse` fails on a BOM
- **Symptom:** `SyntaxError: Unexpected token ﻿ in JSON at position 0`. (Measured with `JSON.parse('﻿{}')`.)
- **Fix:** `JSON.parse(text.replace(/^﻿/, ''))`, and write JSON without a BOM.

### Output of Windows tools in Node
- `child_process` returns bytes. Console tools usually write the OEM code page. `new TextDecoder('ibm866')` and `new TextDecoder('windows-1251')` are both available in Node 18 (Measured), as is `'ibm437'` (Documented: WHATWG encodings).

## cmd.exe and the console

- A fresh console uses the OEM code page (`chcp` prints 866 on Russian Windows, 437 on US English). `chcp 65001` switches the current console, and child programs inherit it.
- Batch files are read in the console code page, so keep them ASCII or set `chcp 65001` first.
- Localized messages from Windows tools appear as mojibake whenever the decoder uses a different code page. For example, `tasklist` errors under Git Bash look like `�訡��:`. (Measured)

## Git

- `git status` prints `"\321\204\320\260\320\271\320\273.txt"` for `файл.txt`. Fix: `git -c core.quotepath=false status`, or set it globally with the user's consent. (Measured)
- Commit messages typed on the command line pass through the shell's encoding problems. Write them to a UTF-8 file and use `git commit -F file`.

## System-wide UTF-8

- Windows 10 1903 and later have "Beta: Use Unicode UTF-8 for worldwide language support" (intl.cpl, Administrative, Change system locale). It sets ACP and OEMCP to 65001. It needs admin rights and a reboot, and some legacy programs show garbage afterwards. This is the user's decision, never the agent's. (Documented)
