---
name: windows-shell
description: "Use when running commands on native Windows in Windows PowerShell 5.1, PowerShell 7, cmd.exe or Git Bash, or when a command fails there with errors such as 'The token '&&' is not a valid statement separator', 'is not recognized as an internal or external command', 'A parameter cannot be found that matches parameter name', arguments that lose their double quotes, or /FI turned into C:/Program Files/Git/FI. Rules for picking the shell, chaining, quoting, exit codes, stderr and background jobs, a tested POSIX-to-PowerShell translation table, and helper scripts that run on stock Windows PowerShell 5.1."
license: MIT
---

# Windows shell rules

Windows has three shells an agent meets: **Windows PowerShell 5.1** (`powershell.exe`, preinstalled, the default on Windows 10/11), **PowerShell 7** (`pwsh.exe`, optional install), and **cmd.exe**. Many agents also run **Git Bash** (MSYS2 bash from Git for Windows). Each has its own syntax. Most failures come from writing bash into one of the others.

## 1. Find out where you are

Run this once per session; it changes nothing:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File <this-skill>/scripts/Get-ShellInfo.ps1
```

Or check by hand: `$PSVersionTable.PSVersion` (5.1 = Windows PowerShell, 7.x = PowerShell 7), `uname -s` in Git Bash prints `MINGW64_NT-...`, and `ver` in cmd prints the Windows version.

A bare `bash` typed in PowerShell or cmd often starts **WSL** (`C:\Windows\System32\bash.exe`), not Git Bash. Git Bash lives at `C:\Program Files\Git\bin\bash.exe`. Call it by full path.

## 2. PowerShell rules (5.1 unless noted)

1. **No `&&` or `||` in 5.1.** You get `The token '&&' is not a valid statement separator in this version.` Use `;` to run commands in sequence and test the result:
   ```powershell
   git --version; if ($LASTEXITCODE -eq 0) { Write-Output 'git works' }
   ```
   Use `$LASTEXITCODE` after native programs and `$?` after cmdlets. PowerShell 7 accepts `&&` and `||`.
2. **Aliases look like Unix commands but are not.** `ls`, `cat`, `rm`, `cp`, `mv`, `echo`, `ps`, `kill`, `sort`, `diff` and `where` are aliases for cmdlets with different parameters. `sc` is `Set-Content`, and in 5.1 `curl` and `wget` are `Invoke-WebRequest`. `ls -la` fails with `A parameter cannot be found that matches parameter name 'la'`, and so does `rm -rf`. Use cmdlet syntax (`Get-ChildItem -Force`, `Remove-Item -Recurse -Force`), or call the real program with its extension: `curl.exe`, `where.exe`, `sc.exe`, `sort.exe`.
3. **Quoting.** Single quotes are literal. Double quotes expand `$var` and `$(expr)`. The escape character is the backtick (`` ` ``), not the backslash, and a backslash is an ordinary character.
4. **Embedded double quotes are dropped for native programs** in 5.1 and in 7.0–7.2: `'say "hi"'` reaches the program as `say hi`. PowerShell 7.3+ passes them correctly, except to batch files. Options: avoid the inner quotes, put the text in a file (`git commit -F msg.txt`), or use `scripts/Invoke-Native.ps1`, which quotes the arguments itself.
5. **Exit codes.** `$LASTEXITCODE` is the last native program's exit code and `$?` is only True/False. End your own scripts with `exit $LASTEXITCODE` when the result matters.
6. **stderr.** In 5.1, `2>&1` on a native program wraps each stderr line in an ErrorRecord and sets `$?` to False even when the exit code is 0. With `$ErrorActionPreference = 'Stop'` the first such line throws. Don't redirect native stderr unless you need it. If you do, judge success by `$LASTEXITCODE` and turn the records into text with `| ForEach-Object { "$_" }`.
7. **Paths with spaces need `&`.** Use `& "C:\Program Files\Git\cmd\git.exe" --version`. A quoted path on its own is just a string.
8. **Environment variables.** Use `$env:NAME = 'value'`, which lasts for this process only. There is no `export` and no `NAME=value command` prefix.
9. **Wildcards in paths.** Use `-LiteralPath` for paths that contain `[` or `]`.
10. **`$IsWindows` does not exist in 5.1**, so it evaluates to `$null` (false) on Windows. Test `$env:OS -eq 'Windows_NT'` instead.
11. **Number and date formatting follow the user's locale.** `'{0}' -f 1.5` and `(1.5).ToString()` print `1,5` on ru-RU or de-DE systems. `"$x"` and `[string]$x` use the invariant culture. For machine-readable output, use `.ToString([Globalization.CultureInfo]::InvariantCulture)`.
12. **.NET methods resolve relative paths against the process directory, not `Get-Location`.** `[IO.File]::WriteAllText('out.txt', ...)` can write somewhere unexpected. Pass full paths, for example `(Join-Path (Get-Location) 'out.txt')`.
13. **`<` and a trailing `&` are parse errors in 5.1.** Pipe instead (`Get-Content in.txt | prog`), and start background work with `Start-Job` or `Start-Process`.
14. **Running PowerShell from another shell.** Use `powershell -NoProfile -NonInteractive -ExecutionPolicy Bypass -File script.ps1`. `Bypass` applies to that process only. With `-File`, `-Items a,b` arrives as the single string `'a,b'`; to pass a real array, use `-Command "& 'script.ps1' -Items a,b"`. For inline code that contains quotes, `$` or pipes, use `-EncodedCommand` (see `scripts/ConvertTo-EncodedCommand.ps1`). Start child code with `$ProgressPreference = 'SilentlyContinue'`, or progress records leak into captured output as `#< CLIXML` text.
15. **`Select-String` is case-insensitive by default**, unlike `grep`. Add `-CaseSensitive` when case matters.

## 3. cmd.exe rules

- Only double quotes quote. `'a b'` is two words that keep their apostrophes.
- `&&`, `||` and `&` work. Variables are `%NAME%`. Inside `( ... )` blocks and `for` loops you need `setlocal EnableDelayedExpansion` and `!NAME!`.
- `set X=1 && cmd` stores `"1 "` with a trailing space. Write `set "X=1" && cmd`.
- `mkdir a\b\c` creates the parent folders. `mkdir -p a\b` creates a folder literally named `-p`.
- Built-in commands want backslashes. `dir C:/Windows` fails with `Parameter format not correct`.
- `timeout /t 5` aborts when stdin is redirected, as it is under agents (`ERROR: Input redirection is not supported`). Use `powershell -NoProfile -Command Start-Sleep 5` instead.
- `.bat` and `.cmd` files need CRLF line endings. Run one batch file from another with `call`, or control never comes back.

## 4. Git Bash (MSYS2) rules

- **Path conversion.** Arguments that look like POSIX paths are rewritten before a native Windows program sees them. `tasklist /FI "IMAGENAME eq node.exe"` fails because `/FI` becomes `C:/Program Files/Git/FI`, and `--prefix=/usr` becomes `--prefix=C:/Program Files/Git/usr`. Turn the conversion off per command with `MSYS_NO_PATHCONV=1 tasklist /FI ...`, or double the slash (`//FI`).
- **Path forms.** `/c/Users/me` is `C:\Users\me`, and `/tmp` is the Windows temp folder. Convert with `cygpath -w /c/x` and `cygpath -u 'C:\x'`.
- **`> nul` creates a real file named `nul`**, which Explorer and `del` cannot remove. In Git Bash use `/dev/null`. Delete a stray file with `rm ./nul` from Git Bash.
- **Output from Windows tools is in the OEM code page** (cp437, cp866 and so on), so localized error messages turn into mojibake. See the `windows-encoding` skill.
- **Git Bash hides missing tools.** Git's `rm`, `cp`, `sed` and `grep` are on its PATH, so `npm run clean` with `rm -rf dist` works in Git Bash but fails in PowerShell, in cmd and on Windows CI with `'rm' is not recognized as an internal or external command`. Test npm scripts from PowerShell.
- Avoid interactive programs: Python's REPL and similar tools need `winpty` in Git Bash.

## 5. POSIX to PowerShell, most used

| Task | bash | Windows PowerShell 5.1+ |
|---|---|---|
| list incl. hidden | `ls -la` | `Get-ChildItem -Force` |
| first / last lines | `head -n 5 f` / `tail -n 5 f` | `Get-Content f -TotalCount 5` / `Get-Content f -Tail 5` |
| search | `grep -rn TODO .` | `Get-ChildItem -Recurse -File \| Select-String -Pattern 'TODO' -CaseSensitive` |
| find files | `find . -name '*.md'` | `Get-ChildItem -Recurse -Filter *.md` |
| which | `which git` | `(Get-Command git).Source` |
| make dirs | `mkdir -p a/b` | `New-Item -ItemType Directory -Force a/b` |
| delete tree | `rm -rf dir` | `Remove-Item -Recurse -Force dir` |
| env for one command | `X=1 cmd` | `$env:X = '1'; cmd; Remove-Item Env:X` |
| discard output | `cmd >/dev/null 2>&1` | `cmd *> $null` |
| JSON field | `jq -r .version package.json` | `(Get-Content package.json -Raw \| ConvertFrom-Json).version` |

The full table, with 70 rows of bash, PowerShell and cmd commands, is in [references/posix-to-powershell.md](references/posix-to-powershell.md). The test suite runs every row.

## 6. Scripts

All scripts run on stock Windows PowerShell 5.1 and on PowerShell 7. They are read-only unless stated otherwise.

- `scripts/Get-ShellInfo.ps1 [-Json]`: shell versions, `&&` support, argument-passing mode, code pages, execution policy, admin status, and what `bash` resolves to.
- `scripts/Invoke-Native.ps1 <program> @(<args>) [-PassThru] [-Encoding 866] [-TimeoutSeconds 60]`: runs a program with exact arguments, decodes its output, and returns the exit code. It refuses unsafe arguments to `.cmd`/`.bat` shims.
- `scripts/ConvertTo-EncodedCommand.ps1 -Command '<code>' [-Shell pwsh]`: prints a `powershell -EncodedCommand ...` line you can paste into Git Bash or cmd.

## 7. More

- [references/gotchas.md](references/gotchas.md): every rule above with the exact error text, its cause, the fix, and where it was measured.
- Text encoding is covered by `windows-encoding`, paths and locks by `windows-paths-files`, and toolchains and PATH by `windows-dev-setup`.
