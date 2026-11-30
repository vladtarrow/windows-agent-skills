# windows-shell gotchas

Each entry gives the symptom you see, the cause, and the fix. Entries marked **Measured** were reproduced on Windows 10 22H2 (build 19045) under a non-admin account with Windows PowerShell 5.1.19041, the ru-RU locale (ANSI code page 1251, OEM code page 866), Git for Windows 2.26 and Node 18.18. The test suite re-checks them on GitHub's `windows-latest` runners. Entries marked **Documented** come from vendor documentation.

## PowerShell

### `&&` and `||` are syntax errors in 5.1
- **Symptom:** `The token '&&' is not a valid statement separator in this version.` (Measured)
- **Cause:** pipeline chain operators arrived in PowerShell 7.0.
- **Fix:** `a; if ($LASTEXITCODE -eq 0) { b }` after native programs, `a; if ($?) { b }` after cmdlets. To run regardless of the result, use `;`.

### Unix-looking aliases take PowerShell parameters
- **Symptom:** `ls -la` and `rm -rf x` fail with `A parameter cannot be found that matches parameter name 'la'` (or `'rf'`). (Measured)
- **Cause:** `ls`, `rm`, `cat`, `cp`, `mv`, `echo`, `ps`, `kill`, `sort`, `diff`, `where` and `sc` are aliases. In 5.1, `curl` and `wget` are aliases for `Invoke-WebRequest`, and `sc` is `Set-Content`. (Measured)
- **Fix:** write the cmdlet (`Get-ChildItem -Force`, `Remove-Item -Recurse -Force`), or call the real program with `.exe`: `curl.exe`, `where.exe`, `sc.exe`, `sort.exe`, `find.exe`.

### `find` and `sort` are Windows tools, not GNU tools
- **Symptom:** `find . -name "*.js"` prints `FIND: Parameter format not correct` and exits with code 2. (Measured)
- **Cause:** `C:\Windows\System32\find.exe` searches text in files, and `sort.exe` is a Windows program. (Measured: `Get-Command find` resolves to `C:\Windows\system32\find.exe`.)
- **Fix:** `Get-ChildItem -Recurse -Filter *.js`; `Sort-Object`.

### Embedded double quotes vanish when calling native programs
- **Symptom:** `python -c "import sys; print(sys.argv[1:])" 'say "hi" now'` prints `['say hi now']`. (Measured in 5.1)
- **Cause:** Windows PowerShell 5.1 and PowerShell 7.0 to 7.2 build the command line without escaping inner quotes. PowerShell 7.3 and later default to `$PSNativeCommandArgumentPassing = 'Windows'`, which escapes them correctly, except for `.bat`/`.cmd` files and a few legacy programs. (Documented: about_Parsing)
- **Fix:** avoid inner quotes; pass text through a file (`git commit -F msg.txt`); use the stop-parsing token `--%`; or run `scripts/Invoke-Native.ps1 python @('-c', '...', 'say "hi" now')`, which escapes every argument itself.

### stderr redirection turns into errors in 5.1
- **Symptom:** `$out = git rev-parse --verify nope 2>&1` leaves `$?` False and gives `ErrorRecord` objects with a `NativeCommandError`. With `$ErrorActionPreference = 'Stop'`, even `git ... 2>$null` throws on the first stderr line. (Measured)
- **Cause:** 5.1 routes redirected native stderr through the PowerShell error stream.
- **Fix:** don't redirect native stderr and check `$LASTEXITCODE`. If you must capture it, set `$ErrorActionPreference = 'Continue'` around the call, convert with `| ForEach-Object { "$_" }`, or use `scripts/Invoke-Native.ps1 -PassThru`, which returns stdout and stderr as plain strings.

### `$?` is not the exit code
- **Symptom:** `if ($? -eq 0)` never works.
- **Cause:** `$?` is a Boolean. The exit code is `$LASTEXITCODE`, which stays unchanged until the next native program runs.
- **Fix:** `if ($LASTEXITCODE -ne 0) { throw "failed: $LASTEXITCODE" }`.

### A quoted path is a string, not a command
- **Symptom:** `"C:\Program Files\Git\cmd\git.exe" --version` gives `Unexpected token '--version'`.
- **Fix:** use the call operator: `& "C:\Program Files\Git\cmd\git.exe" --version`.

### `NAME=value command` and `export` do not exist
- **Fix:** `$env:NAME = 'value'; command; Remove-Item Env:NAME`. Variables set this way last for the current process and its children only.

### `$IsWindows` is `$null` in Windows PowerShell 5.1
- **Symptom:** `if ($IsWindows) { ... }` silently takes the non-Windows branch on Windows. Under `Set-StrictMode -Version 2.0` or higher it throws instead: `The variable '$IsWindows' cannot be retrieved because it has not been set.` (Measured)
- **Fix:** `$env:OS -eq 'Windows_NT'`, or `[Environment]::OSVersion.Platform -eq 'Win32NT'`.

### Numbers and dates use the user's locale
- **Symptom:** on ru-RU, `'{0}' -f 1.5` and `(1.5).ToString()` print `1,5`, while `"$(1.5)"` prints `1.5`. (Measured)
- **Fix:** for files, JSON and anything parsed later, use `[string]$x`, `"$x"`, or `$x.ToString([Globalization.CultureInfo]::InvariantCulture)`. For dates use `.ToString('s')` or `.ToString('o')`. Custom formats containing `:` or `/` use the locale's separators.

### .NET methods ignore `Set-Location`
- **Symptom:** `[IO.File]::WriteAllText('out.txt', 'x')` writes into the folder the process started in. (Measured: after `Push-Location C:\temp\x`, `[IO.Path]::GetFullPath('rel.txt')` still points at the startup folder.)
- **Fix:** pass full paths: `Join-Path (Get-Location) 'out.txt'` or `(Resolve-Path file).Path`. For a new file, use `$ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath('out.txt')`.

### `<` and a trailing `&` do not parse
- **Symptom:** `The '<' operator is reserved for future use.` and `The ampersand (&) character is not allowed.` (Measured in 5.1)
- **Fix:** `Get-Content in.txt | program`; `Start-Job { ... }` or `Start-Process program -NoNewWindow`.

### `powershell -File` does not parse arrays
- **Symptom:** `powershell -File x.ps1 -Items a,b` gives the script one string, `'a,b'`, instead of two items. (Measured: `count=1 first=[a,b]`.)
- **Cause:** with `-File`, the remaining arguments are passed as literal strings, not parsed as PowerShell syntax.
- **Fix:** `powershell -Command "& 'C:\path\x.ps1' -Items a,b"` (Measured: `count=2`), or make the script split comma-separated values. The scripts in this pack accept both forms where it matters.

### Child PowerShell prints `#< CLIXML`
- **Symptom:** captured output of `powershell -EncodedCommand ...` starts with `#< CLIXML` and XML about "Preparing modules for first use." (Measured)
- **Cause:** progress records are serialized to the redirected stream.
- **Fix:** begin the child code with `$ProgressPreference = 'SilentlyContinue';`. `scripts/ConvertTo-EncodedCommand.ps1` does this for you.

### Scripts are blocked by execution policy
- **Symptom:** `File ...\x.ps1 cannot be loaded because running scripts is disabled on this system.` (Measured: the LocalMachine policy is `Restricted` on a default Windows 10 Home install.)
- **Fix:** run `powershell -NoProfile -ExecutionPolicy Bypass -File x.ps1`, which affects only that process. A lasting change (`Set-ExecutionPolicy -Scope CurrentUser RemoteSigned`) is a security setting, so ask the user. See `windows-dev-setup`.

### `Select-String` and `Sort-Object -Unique` ignore case
- **Symptom:** `grep`-style searches match more lines than expected, and `Sort-Object -Unique` merges `a` and `A`. (Measured)
- **Fix:** `Select-String -CaseSensitive` and `Sort-Object -Unique -CaseSensitive`. (Measured in 5.1: `'a','A','b' | Sort-Object -Unique -CaseSensitive` keeps all three.)

### `Tee-Object` and `Out-File` write UTF-16 in 5.1
- **Symptom:** a file written with `>`, `Out-File` or `Tee-Object` shows `NUL` bytes or "spaced out" text in other tools. (Measured: bytes `FF FE 61 00` for `abc`.)
- **Fix:** see `windows-encoding`. Use `Set-Content -Encoding UTF8`, or `[IO.File]::WriteAllText($full, $text, (New-Object Text.UTF8Encoding $false))`.

## cmd.exe

### Quotes and spaces
- Single quotes are ordinary characters: `echo 'a b'` prints `'a b'`. (Measured)
- `set X=1 && echo [%X%]` stores `1 ` with a trailing space (prints `[1 ]`). `set "X=1"` stores `1`. (Measured)
- `echo text > f.txt` writes `text ` plus CRLF, 7 bytes; `echo text> f.txt` writes 6. (Measured)

### `%VAR%` is expanded when the line is read
- **Symptom:** `git --version & echo %ERRORLEVEL%` prints the exit code from before the line started, and the same happens for variables set inside `( ... )` blocks.
- **Fix:** put `echo %ERRORLEVEL%` on its own line. In blocks, use `setlocal EnableDelayedExpansion` and `!VAR!`.

### `mkdir -p` and forward slashes
- `mkdir -p a\b` creates a folder named `-p` plus `a\b`. Plain `mkdir a\b\c` already creates the parents. (Measured)
- `dir C:/Windows` fails with `Parameter format not correct - "Windows".` because built-ins read `/W` as a switch. (Measured)

### `timeout` fails under agents
- **Symptom:** `ERROR: Input redirection is not supported, exiting the process immediately.` (Measured)
- **Fix:** `powershell -NoProfile -Command Start-Sleep 5`, or `ping -n 6 127.0.0.1 >nul` to wait about 5 seconds.

### Batch files
- They need CRLF line endings: with LF, labels and `goto` can misbehave. Keep `*.bat text eol=crlf` and `*.cmd text eol=crlf` in `.gitattributes`.
- Running `other.cmd` from a batch file without `call` never returns to the caller.
- In a batch file, `for` variables are `%%a`; at the prompt or in `cmd /c` they are `%a`.

### Localized output
- cmd and most Windows tools print messages in the system language and OEM code page. Never parse their text (for example `dir | find "bytes free"`, which is `байт свободно` on Russian Windows). Use PowerShell objects or exit codes. (Measured)

## Git Bash (MSYS2)

### Arguments are rewritten as paths
- **Symptom:** `tasklist /FI "IMAGENAME eq explorer.exe"` fails with `Invalid argument/option - 'C:/Program Files/Git/FI'`, shown as cp866 mojibake on Russian Windows. (Measured)
- **Measured conversions** passed to a native program: `/c/Users` becomes `C:/Users`, `/tmp/x` becomes `C:/Users/<user>/AppData/Local/Temp/x`, `--prefix=/usr` becomes `--prefix=C:/Program Files/Git/usr`, and `a:/b` is left unchanged.
- **Fix:** `MSYS_NO_PATHCONV=1 tasklist /FI "IMAGENAME eq explorer.exe"` (measured: works), or `//FI`. `MSYS2_ARG_CONV_EXCL='*'` does the same for MSYS2 builds that read it.

### `> nul` makes an undeletable-looking file
- **Symptom:** a file named `nul` appears in the repository, and Explorer or `del nul` cannot remove it. (Measured: `echo x > nul` in Git Bash created a 2-byte file named `nul`.)
- **Fix:** use `/dev/null` in Git Bash. Remove the file with `rm ./nul` from Git Bash (measured: works), or from PowerShell with `Remove-Item -LiteralPath "\\?\$((Get-Location).Path)\nul"`.

### `ln -s` silently copies
- **Symptom:** `ln -s src link` exits 0, but `link` is an independent copy. (Measured)
- **Cause:** MSYS emulates symlinks by copying unless `MSYS=winsymlinks:nativestrict` is set. Native symlinks then need admin or Developer Mode: `Operation not permitted` (measured).
- **Fix:** for folders, use a junction from PowerShell: `New-Item -ItemType Junction -Path link -Target src`.

### Git Bash finds tools that PowerShell and CI do not
- **Symptom:** `npm run clean` with `"clean": "rm -rf dist"` works from Git Bash but fails from PowerShell with `'rm' is not recognized as an internal or external command, operable program or batch file.` (Measured)
- **Cause:** npm runs scripts with `cmd.exe`. Started from Git Bash, cmd inherits a PATH that includes Git's `usr\bin` with `rm.exe`.
- **Fix:** test from PowerShell. Make scripts portable (see `port-to-windows`).

### `ps` shows only MSYS processes
- `ps aux` works but lists only processes started by MSYS. `ps -W` shows all Windows processes. (Measured: 25 lines against 501.)

### CRLF scripts
- Git Bash ran a CRLF-terminated script without complaint (measured), but the same file fails on Linux, WSL and in containers with `$'\r': command not found`. Keep `*.sh` as LF with `.gitattributes`; see `port-to-windows`.

### `bash` from PowerShell may be WSL
- **Symptom:** `bash -c "..."` from PowerShell or cmd runs in WSL, or prints a WSL error as UTF-16 text that looks like `w s l : ...` with spaces between the letters. (Measured: `where.exe bash` lists `C:\Windows\System32\bash.exe` first.)
- **Fix:** call Git Bash by full path: `& "C:\Program Files\Git\bin\bash.exe" -lc "..."`. `scripts/Get-ShellInfo.ps1` reports what `bash` resolves to.
