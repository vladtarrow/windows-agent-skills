# POSIX commands translated to Windows PowerShell and cmd.exe

Every PowerShell cell works in Windows PowerShell 5.1 and PowerShell 7. The test suite (`tests/translations.Tests.ps1`) runs every bash, PowerShell and cmd cell in a scratch folder on Windows and checks the exit codes. For about a dozen rows it also checks that bash and PowerShell print the same output. A row is skipped only where its note says so.

Fixture files used by the cells: `a.txt` (lines `line1` to `line10`), `b.txt`, `data.csv` (`name,qty` plus three rows), `package.json` (version `1.2.3`), `old.txt`, `app.log`, `x.log`, and the folders `src/` and `dir/`.

`—` means there is no reasonable one-liner. In Markdown, `\|` inside a cell is a plain `|`.

## Files and text

| Task | bash | Windows PowerShell 5.1+ | cmd.exe | Notes |
|---|---|---|---|---|
| list incl. hidden | `ls -la` | `Get-ChildItem -Force` | `dir /a` | `ls -la` in PowerShell fails: `-la` is not a parameter. |
| print a file | `cat a.txt` | `Get-Content a.txt` | `type a.txt` | Add `-Encoding UTF8` in 5.1 for UTF-8 files without a BOM. |
| first lines | `head -n 3 a.txt` | `Get-Content a.txt -TotalCount 3` | — | |
| last lines | `tail -n 3 a.txt` | `Get-Content a.txt -Tail 3` | — | |
| follow a log | `tail -f app.log` | `Get-Content app.log -Wait -Tail 10` | — | Not tested: never returns. |
| count lines | `wc -l < a.txt` | `(Get-Content a.txt \| Measure-Object -Line).Lines` | `find /c /v "" < a.txt` | |
| search a file | `grep -n line1 a.txt` | `Select-String -Pattern 'line1' -Path a.txt -CaseSensitive` | `findstr /n "line1" a.txt` | `Select-String` ignores case unless `-CaseSensitive`. |
| search, ignore case | `grep -i LINE a.txt` | `Select-String -Pattern 'LINE' -Path a.txt` | `findstr /i "LINE" a.txt` | |
| lines not matching | `grep -v line1 a.txt` | `Select-String -Pattern 'line1' -Path a.txt -NotMatch -CaseSensitive` | `findstr /v "line1" a.txt` | |
| search recursively | `grep -rn TODO .` | `Get-ChildItem -Recurse -File \| Select-String -Pattern 'TODO' -CaseSensitive` | `findstr /s /n "TODO" *` | `find` in cmd and PowerShell is `find.exe`, a text search tool, not GNU find. |
| find files by name | `find . -name '*.txt'` | `Get-ChildItem -Recurse -Filter *.txt` | `dir /s /b *.txt` | |
| file exists? | `test -f a.txt && echo yes` | `if (Test-Path a.txt -PathType Leaf) { 'yes' }` | `if exist a.txt echo yes` | |
| folder exists? | `test -d src && echo yes` | `if (Test-Path src -PathType Container) { 'yes' }` | `if exist src\ echo yes` | |
| write a file | `echo "text" > f.txt` | `Set-Content -Path f.txt -Value 'text' -Encoding UTF8` | `echo text> f.txt` | 5.1 `Set-Content` writes the ANSI code page by default, and `-Encoding UTF8` adds a BOM. cmd `echo text > f.txt` keeps the space before `>`. |
| append | `echo "more" >> f.txt` | `Add-Content -Path f.txt -Value 'more' -Encoding UTF8` | `echo more>> f.txt` | |
| concatenate | `cat a.txt b.txt > all.txt` | `Get-Content a.txt, b.txt -Encoding UTF8 \| Set-Content all.txt -Encoding UTF8` | `copy /b a.txt+b.txt all.txt` | |
| replace in file | `sed -i 's/line1/LINE1/g' a.txt` | `$p = (Resolve-Path a.txt).Path; [IO.File]::WriteAllText($p, ((Get-Content $p -Raw -Encoding UTF8) -replace 'line1', 'LINE1'), (New-Object Text.UTF8Encoding $false))` | — | Writes UTF-8 without BOM. `.NET` needs the full path. |
| sort, unique | `sort -u a.txt` | `Get-Content a.txt \| Sort-Object -Unique -CaseSensitive` | `sort a.txt` | Without `-CaseSensitive`, `a` and `A` collapse. cmd `sort` has no unique option. |
| count by value | `cut -d, -f1 data.csv \| sort \| uniq -c` | `Import-Csv data.csv \| Group-Object name \| Select-Object Count, Name` | — | |
| pick a column | `cut -d, -f2 data.csv` | `Get-Content data.csv \| ForEach-Object { ($_ -split ',')[1] }` | `for /f "tokens=2 delims=," %a in (data.csv) do @echo %a` | In a `.cmd` file write `%%a`. |
| JSON field | `jq -r .version package.json` | `(Get-Content package.json -Raw \| ConvertFrom-Json).version` | — | Git Bash lacks `jq`. |
| compare files | `diff a.txt b.txt` | `git diff --no-index a.txt b.txt` | `fc a.txt b.txt` | Nonzero exit when files differ. `diff` in PowerShell is `Compare-Object`. |
| SHA-256 | `sha256sum a.txt` | `(Get-FileHash a.txt -Algorithm SHA256).Hash.ToLower()` | `certutil -hashfile a.txt SHA256` | |
| Base64 of a file | `base64 -w0 a.txt` | `[Convert]::ToBase64String([IO.File]::ReadAllBytes((Resolve-Path a.txt).Path))` | — | |
| here-string to file | `printf 'a\nb\n' > two.txt` | ``"a`nb" \| Set-Content two.txt`` | `(echo a& echo b)> two.txt` | Multi-line here-strings `@' ... '@` need the closing `'@` at column 0. |
| tee | `git --version \| tee out.txt` | `git --version \| Tee-Object -FilePath out.txt` | — | 5.1 `Tee-Object` writes UTF-16LE. |

## Files and folders

| Task | bash | Windows PowerShell 5.1+ | cmd.exe | Notes |
|---|---|---|---|---|
| make folders | `mkdir -p x/y/z` | `New-Item -ItemType Directory -Force x/y/z` | `mkdir x\y\z` | cmd `mkdir -p` makes a folder named `-p`. |
| create empty file | `touch new.txt` | `if (-not (Test-Path new.txt)) { New-Item -ItemType File new.txt \| Out-Null }` | `type nul > new.txt` | |
| copy file | `cp a.txt c.txt` | `Copy-Item a.txt c.txt` | `copy a.txt c.txt` | |
| copy folder | `cp -r src dst` | `Copy-Item -Recurse src dst` | `xcopy /e /i /q src dst` | If `dst` exists, both bash and PowerShell create `dst/src`. |
| move / rename | `mv old.txt new-name.txt` | `Move-Item old.txt new-name.txt` | `move old.txt new-name.txt` | |
| delete file | `rm -f a.txt` | `Remove-Item -Force -ErrorAction SilentlyContinue a.txt` | `del /f /q a.txt` | |
| delete folder | `rm -rf dir` | `Remove-Item -Recurse -Force dir` | `rmdir /s /q dir` | Locked files stop it; see `windows-paths-files`. |
| delete by pattern | `find . -name '*.log' \| xargs rm` | `Get-ChildItem -Recurse -Filter *.log \| Remove-Item` | `del /s /q *.log` | |
| folder size | `du -sh src` | `'{0:N1} KB' -f ((Get-ChildItem src -Recurse -File \| Measure-Object Length -Sum).Sum / 1KB)` | `dir /s src` | |
| file name | `basename /a/b/c.txt` | `Split-Path -Leaf 'C:\a\b\c.txt'` | `for %f in ("C:\a\b\c.txt") do @echo %~nxf` | |
| parent folder | `dirname /a/b/c.txt` | `Split-Path -Parent 'C:\a\b\c.txt'` | `for %f in ("C:\a\b\c.txt") do @echo %~dpf` | |
| absolute path | `realpath a.txt` | `(Resolve-Path a.txt).Path` | `for %f in (a.txt) do @echo %~ff` | |
| directory link | `ln -s src srclink` | `New-Item -ItemType Junction -Path srclink -Target (Resolve-Path src).Path` | `mklink /j srclink src` | Junctions need no admin. PowerShell 7 rejects a relative target (`Creating a junction requires an absolute path for the target.`); 5.1 accepts it. Symbolic links need admin or Developer Mode. Git Bash `ln -s` exits 0 but copies the folder unless `MSYS=winsymlinks:nativestrict` is set. |
| make executable | `chmod +x run.sh` | `git update-index --chmod=+x run.sh` | — | Not tested: needs a git repository. Windows has no executable bit; git records it. |
| tar archive | `tar -czf out.tgz src && tar -tzf out.tgz` | `tar -czf out.tgz src; tar -tzf out.tgz` | `tar -czf out.tgz src && tar -tzf out.tgz` | `tar.exe` ships with Windows 10 1803 and later. |
| zip archive | — | `Compress-Archive -Path src -DestinationPath out.zip; Expand-Archive out.zip -DestinationPath unzipped` | — | Git Bash lacks `zip`. |

## Environment, processes and control flow

| Task | bash | Windows PowerShell 5.1+ | cmd.exe | Notes |
|---|---|---|---|---|
| set variable | `export APP_MODE=test` | `$env:APP_MODE = 'test'` | `set "APP_MODE=test"` | Lasts for the current process. `set X=1 && ...` keeps a trailing space; quote it. |
| variable for one command | `NODE_ENV=production node -e "console.log(process.env.NODE_ENV)"` | `$env:NODE_ENV = 'production'; node -e "console.log(process.env.NODE_ENV)"; Remove-Item Env:NODE_ENV` | `set "NODE_ENV=production" && node -e "console.log(process.env.NODE_ENV)"` | |
| read variable | `echo "$HOME"` | `$env:USERPROFILE` | `echo %USERPROFILE%` | Native Windows programs often see no `HOME`. |
| list variables | `env` | `Get-ChildItem Env:` | `set` | |
| empty variable? | `[ -z "$NOPE" ] && echo empty` | `if (-not $env:NOPE) { 'empty' }` | `if not defined NOPE echo empty` | |
| command output to variable | `v=$(git --version)` | `$v = git --version` | `for /f "delims=" %v in ('git --version') do @set "V=%v"` | |
| discard output | `git --version > /dev/null 2>&1` | `git --version *> $null` | `git --version >nul 2>&1` | In Git Bash `> nul` creates a file named `nul`. |
| last exit code | `echo $?` | `$LASTEXITCODE` | `echo %ERRORLEVEL%` | In cmd, `%ERRORLEVEL%` on the same line as the command shows the old value. |
| and-then | `git --version && echo ok` | `git --version; if ($LASTEXITCODE -eq 0) { 'ok' }` | `git --version && echo ok` | PowerShell 7 also accepts `&&`. |
| or-else | `git rev-parse --git-dir 2>/dev/null \|\| echo 'not a repo'` | `git rev-parse --git-dir; if ($LASTEXITCODE -ne 0) { 'not a repo' }` | `git rev-parse --git-dir 2>nul \|\| echo not a repo` | In 5.1 with `$ErrorActionPreference = 'Stop'`, native `2>$null` throws on the first stderr line, so the PowerShell cell does not redirect. |
| loop over files | `for f in *.txt; do echo "$f"; done` | `Get-ChildItem *.txt \| ForEach-Object { $_.Name }` | `for %f in (*.txt) do @echo %f` | |
| number range | `seq 1 5` | `1..5` | `for /l %i in (1,1,5) do @echo %i` | |
| sleep | `sleep 1` | `Start-Sleep -Seconds 1` | `ping -n 2 127.0.0.1 >nul` | cmd `timeout` aborts when stdin is redirected. |
| run in background | `sleep 1 &` | `$job = Start-Job { Start-Sleep -Seconds 1 }` | `start "" /b cmd /c "exit 0"` | A trailing `&` is a parse error in 5.1. |
| which program | `which git` | `(Get-Command git).Source` | `where git` | In PowerShell `where` is `Where-Object`; use `where.exe`. |
| list processes | `ps aux` | `Get-Process` | `tasklist` | Git Bash `ps` shows only MSYS processes; `ps -W` shows all. |
| stop a process | `kill 1234` | `Stop-Process -Id 1234` | `taskkill /PID 1234` | Not tested: stops a process. Ask the user first. |
| who uses a port | `lsof -i :3000` | `Get-NetTCPConnection -LocalPort 3000 -State Listen -ErrorAction SilentlyContinue` | `netstat -ano \| findstr :3000` | Nonzero exit when nothing listens. Git Bash lacks `lsof`. |
| current folder | `pwd` | `(Get-Location).Path` | `cd` | |
| go home | `cd ~` | `Set-Location ~` | `cd /d %USERPROFILE%` | |
| OS version | `uname -a` | `[Environment]::OSVersion.VersionString` | `ver` | |
| CPU count | `nproc` | `[Environment]::ProcessorCount` | `echo %NUMBER_OF_PROCESSORS%` | |
| user name | `whoami` | `[Environment]::UserName` | `whoami` | |
| am I admin? | `[ "$(id -u)" = 0 ] && echo root` | `([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)` | `net session >nul 2>&1 && echo admin` | Nonzero exit when not admin or not root. |
| UTC timestamp | `date -u +%Y-%m-%dT%H:%M:%SZ` | `[DateTime]::UtcNow.ToString('s') + 'Z'` | — | Format strings with `:` follow the locale's time separator. `'s'` is culture-invariant. |
| Unix time | `date +%s` | `[DateTimeOffset]::UtcNow.ToUnixTimeSeconds()` | — | |
| download | `curl -L -o page.html https://example.com` | `curl.exe -L -o page.html https://example.com` | `curl -L -o page.html https://example.com` | Not tested: network. In 5.1, `curl` without `.exe` is `Invoke-WebRequest`. |
| stdin from file | `sort < a.txt` | `Get-Content a.txt \| Sort-Object` | `sort < a.txt` | `<` is a parse error in PowerShell. |
