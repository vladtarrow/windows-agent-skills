<#
.SYNOPSIS
Scans a repository for things that break on native Windows: POSIX commands in npm scripts, bash-only
entry points, Unix-only APIs in Node/Python/Go/Rust code, line-ending traps, file names Windows
cannot check out, and CI without a Windows job. Read-only; runs on any OS.

.DESCRIPTION
Every finding has a rule id, a severity, file:line, the offending text and a concrete fix:
  error  will fail on Windows (for example rm -rf in an npm script, import fcntl, aux.js in the repo)
  warn   likely to fail or behave differently (open() without encoding=, spawn('npm'), CRLF risk)
  info   worth a look (Makefile, signals, shell=True)
It reads `git ls-files` when the folder is a git repository (so ignored files are skipped and names that
cannot exist on Windows are still seen), and walks the folder otherwise.

.EXAMPLE
& .\Find-PosixAssumptions.ps1 -Path C:\src\some-repo

.EXAMPLE
& .\Find-PosixAssumptions.ps1 -Path . -Json | Out-File findings.json -Encoding UTF8

.EXAMPLE
& .\Find-PosixAssumptions.ps1 -Path . -FailOnSeverity error     # exit 1 if any error, for CI
#>
[CmdletBinding()]
param(
    [Parameter(Position = 0)][string]$Path = '.',
    [switch]$Json,
    # Exit with code 1 when a finding of this severity (or worse) exists.
    [ValidateSet('none', 'error', 'warn', 'info')][string]$FailOnSeverity = 'none',
    [int]$MaxFileKB = 512,
    [string[]]$ExcludeDir = @('node_modules', '.git', 'dist', 'build', 'out', 'vendor', '.venv', 'venv', 'env', 'target', '__pycache__', '.next', '.nuxt', 'coverage', '.tox', 'site-packages', 'third_party'),
    # More folders to skip, added to -ExcludeDir (comma-separated values are split).
    [string[]]$ExtraExcludeDir = @(),
    # Base folder length assumed for the long-path check (C:\Users\someone\source\repos\project\).
    [int]$BaseLength = 60
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$root = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\', '/')
$findings = New-Object System.Collections.Generic.List[object]

function Add-Finding {
    param([string]$Rule, [string]$Severity, [string]$File, [int]$Line, [string]$Text, [string]$Fix)
    $t = ($Text -replace '\s+', ' ').Trim()
    if ($t.Length -gt 140) { $t = $t.Substring(0, 137) + '...' }
    $findings.Add([pscustomobject]@{ Severity = $Severity; Rule = $Rule; File = $File; Line = $Line; Text = $t; Fix = $Fix })
}

function Invoke-GitText {
    param([string[]]$GitArgs)
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $git) { return $null }
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $git.Source
    $psi.Arguments = ($GitArgs | ForEach-Object { if ($_ -match '[\s"]') { '"' + ($_ -replace '"', '\"') + '"' } else { $_ } }) -join ' '
    $psi.WorkingDirectory = $root
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding $false
    $p = [Diagnostics.Process]::Start($psi)
    $null = $p.StandardError.ReadToEndAsync()
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit()
    if ($p.ExitCode -ne 0) { return $null }
    return $out
}

# ---------------------------------------------------------------- file list
$isGit = $false
$files = New-Object System.Collections.Generic.List[string]
$symlinks = New-Object System.Collections.Generic.List[string]
$staged = Invoke-GitText @('-c', 'core.quotepath=false', 'ls-files', '-s', '-z')
if ($null -ne $staged -and (Test-Path -LiteralPath (Join-Path $root '.git'))) {
    $isGit = $true
    foreach ($entry in $staged.Split([char]0)) {
        if (-not $entry) { continue }
        $tab = $entry.IndexOf("`t")
        if ($tab -lt 0) { continue }
        $meta = $entry.Substring(0, $tab)
        $name = $entry.Substring($tab + 1)
        if ($meta.StartsWith('120000')) { $symlinks.Add($name) }
        $files.Add($name)
    }
    $untracked = Invoke-GitText @('-c', 'core.quotepath=false', 'ls-files', '--others', '--exclude-standard', '-z')
    if ($untracked) { foreach ($u in $untracked.Split([char]0)) { if ($u) { $files.Add($u) } } }
} else {
    foreach ($f in [IO.Directory]::EnumerateFiles($root, '*', [IO.SearchOption]::AllDirectories)) {
        $rel = $f.Substring($root.Length).TrimStart('\', '/') -replace '\\', '/'
        $files.Add($rel)
    }
}
$ExcludeDir = @($ExcludeDir) + @($ExtraExcludeDir | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().Trim('/', '\') } | Where-Object { $_ })
$excludeRegex = '(^|/)(' + (($ExcludeDir | ForEach-Object { [regex]::Escape($_) }) -join '|') + ')(/|$)'
# -CaseSensitive matters: plain Sort-Object -Unique would merge README.md and readme.md.
$allFiles = @($files | Sort-Object -Unique -CaseSensitive)
$files = @($allFiles | Where-Object { $_ -notmatch $excludeRegex })
# Tracked names break a Windows checkout even inside excluded folders (build/aux.js), so in a git
# repository the name checks see every tracked file; a folder walk keeps the exclusions.

# ---------------------------------------------------------------- names that break checkout
$reserved = @('CON', 'PRN', 'AUX', 'NUL') + (1..9 | ForEach-Object { "COM$_" }) + (1..9 | ForEach-Object { "LPT$_" })
$bad = [char[]]'<>:"|?*\'
$spell = @{}
$nameFiles = $files
if ($isGit) { $nameFiles = $allFiles }
foreach ($f in $nameFiles) {
    foreach ($c in $f.Split('/')) {
        if (-not $c) { continue }
        if ($reserved -contains $c.Split('.')[0].TrimEnd(' ').ToUpperInvariant()) {
            Add-Finding 'name-reserved' 'error' $f 0 $c 'Rename it: CON, PRN, AUX, NUL, COM1-9 and LPT1-9 are device names on Windows, with any extension.'
        }
        if (@($c.ToCharArray() | Where-Object { ($bad -contains $_) -or [int]$_ -lt 32 }).Count -gt 0) {
            Add-Finding 'name-invalid-char' 'error' $f 0 $c 'Rename it: < > : " | ? * \ and control characters are not allowed in Windows file names.'
        }
        if ($c.EndsWith('.') -or $c.EndsWith(' ')) {
            Add-Finding 'name-trailing-dot' 'error' $f 0 $c 'Rename it: Windows strips a trailing dot or space, so the file cannot be checked out as named.'
        }
    }
    $acc = ''
    foreach ($c in $f.Split('/')) {
        if ($acc) { $acc = "$acc/$c" } else { $acc = $c }
        $k = $acc.ToLowerInvariant()
        if (-not $spell.ContainsKey($k)) { $spell[$k] = $acc }
        elseif ($spell[$k] -cne $acc) {
            Add-Finding 'name-case-collision' 'error' $acc 0 "$acc vs $($spell[$k])" 'Rename one: Windows treats names that differ only by case as the same file.'
            $spell[$k] = $acc
        }
    }
    if (($BaseLength + $f.Length) -gt 259) {
        Add-Finding 'path-too-long' 'warn' $f 0 "$($BaseLength + $f.Length) characters with a $BaseLength-character clone folder" 'Shorten the path, or document git config core.longpaths true (git otherwise skips the file silently).'
    }
}
foreach ($s in $symlinks) {
    Add-Finding 'git-symlink' 'warn' $s 0 'symbolic link in the repository' 'Git for Windows checks symlinks out as text files (core.symlinks=false). Replace with a real file, a copy step, or a junction created by a setup script.'
}

# ---------------------------------------------------------------- line endings
$gaPath = Join-Path $root '.gitattributes'
$gaText = ''
if (Test-Path -LiteralPath $gaPath) { $gaText = [IO.File]::ReadAllText($gaPath) }
$hasSh = @($files | Where-Object { $_ -like '*.sh' }).Count -gt 0
if ($gaText -notmatch '(?m)^\s*\*\s+text=auto' -and $gaText -notmatch 'eol=') {
    $sev = 'warn'
    if ($hasSh) { $sev = 'error' }
    Add-Finding 'no-gitattributes-eol' $sev '.gitattributes' 0 'no line-ending rules' 'Add: "* text=auto eol=lf", "*.bat text eol=crlf", "*.cmd text eol=crlf" (Git for Windows defaults to core.autocrlf=true, so shell scripts get CRLF and fail in WSL, Docker and CI).'
}

$textExt = @('.sh', '.bash', '.bat', '.cmd', '.ps1', '.js', '.mjs', '.cjs', '.ts', '.tsx', '.mts', '.cts', '.jsx', '.py', '.go', '.rs', '.json', '.yml', '.yaml', '.toml')
foreach ($f in $files) {
    $ext = [IO.Path]::GetExtension($f).ToLowerInvariant()
    if (@('.sh', '.bash', '.bat', '.cmd') -notcontains $ext) { continue }
    $full = Join-Path $root $f
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $bytes = [IO.File]::ReadAllBytes($full)
    $crlf = 0; $lf = 0
    for ($i = 0; $i -lt $bytes.Length; $i++) {
        if ($bytes[$i] -eq 10) { if ($i -gt 0 -and $bytes[$i - 1] -eq 13) { $crlf++ } else { $lf++ } }
    }
    if (($ext -eq '.sh' -or $ext -eq '.bash') -and $crlf -gt 0) {
        Add-Finding 'sh-crlf' 'error' $f 0 "$crlf CRLF line endings" 'Convert to LF and add "*.sh text eol=lf" to .gitattributes; bash on Linux fails with $''\r'': command not found.'
    }
    if (($ext -eq '.bat' -or $ext -eq '.cmd') -and $lf -gt 0 -and $crlf -eq 0) {
        Add-Finding 'bat-lf' 'warn' $f 0 'LF line endings' 'Batch files need CRLF: add "*.bat text eol=crlf" and "*.cmd text eol=crlf" to .gitattributes.'
    }
}

# ---------------------------------------------------------------- package.json scripts
$scriptRules = @(
    @{ Id = 'npm-rm'; Sev = 'error'; Re = '(^|&&|\|\||;|\|)\s*rm\s+-'; Msg = 'rm is not a cmd.exe command'; Fix = 'Use rimraf <dir>, or node -e "require(''fs'').rmSync(''dist'',{recursive:true,force:true})".' },
    @{ Id = 'npm-cp-mv'; Sev = 'error'; Re = '(^|&&|\|\||;|\|)\s*(cp|mv)\s'; Msg = 'cp/mv are not cmd.exe commands'; Fix = 'Use node -e "require(''fs'').cpSync(''a'',''b'',{recursive:true})" (Node 16.7+), or cpy-cli / shx.' },
    @{ Id = 'npm-mkdir-p'; Sev = 'error'; Re = '(^|&&|\|\||;|\|)\s*mkdir\s+-p\b'; Msg = 'cmd.exe mkdir -p creates a folder named -p'; Fix = 'Use node -e "require(''fs'').mkdirSync(''a/b'',{recursive:true})" or mkdirp.' },
    @{ Id = 'npm-env-prefix'; Sev = 'error'; Re = '(^|&&|\|\||;)\s*[A-Za-z_][A-Za-z0-9_]*=[^\s=]*\s+\S'; Msg = 'VAR=value command is POSIX syntax'; Fix = 'Use cross-env VAR=value command, or set the value in code/config.' },
    @{ Id = 'npm-export'; Sev = 'error'; Re = '(^|&&|\|\||;)\s*export\s+[A-Za-z_]'; Msg = 'export does not exist in cmd.exe'; Fix = 'Use cross-env, or a .env file loaded by the program.' },
    @{ Id = 'npm-posix-tool'; Sev = 'error'; Re = '(^|&&|\|\||;|\|)\s*(cat|grep|sed|awk|which|chmod|ln|touch|xargs|head|tail|sleep|true|false|test|basename|dirname)\b'; Msg = 'POSIX tool not available in cmd.exe'; Fix = 'Replace with a Node or Python one-liner, or a package (shx, rimraf, cpy-cli, cross-env).' },
    @{ Id = 'npm-shell-script'; Sev = 'error'; Re = '(^|&&|\|\||;)\s*(\./[\w./-]+\.sh|(ba)?sh\s+[\w./-]+)'; Msg = 'runs a shell script'; Fix = 'Port it to node scripts/<name>.mjs (or Python), or ship a .ps1 next to the .sh and pick by platform.' },
    @{ Id = 'npm-single-quotes'; Sev = 'error'; Re = "'[^']*'"; Msg = 'cmd.exe passes single quotes literally'; Fix = 'Use escaped double quotes in package.json: \"src/**/*.js\".' },
    @{ Id = 'npm-dollar-var'; Sev = 'error'; Re = '(?<![\w])\$\{?[A-Za-z_][A-Za-z0-9_]*'; Msg = '$VAR is not expanded by cmd.exe'; Fix = 'Read the variable in code, or use cross-env-shell / a Node script.' },
    @{ Id = 'npm-background-amp'; Sev = 'error'; Re = '(?<![&|>])&(?![&>])'; Msg = 'a single & runs commands one after another in cmd.exe, not in parallel'; Fix = 'Use concurrently "a" "b" or npm-run-all -p a b.' },
    @{ Id = 'npm-dev-null'; Sev = 'error'; Re = '/dev/null'; Msg = '/dev/null does not exist for cmd.exe'; Fix = 'Drop the redirection or handle output in a Node script.' }
)
foreach ($pj in @($files | Where-Object { $_ -match '(^|/)package\.json$' })) {
    $full = Join-Path $root $pj
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    $text = [IO.File]::ReadAllText($full)
    $obj = $null
    try { $obj = $text | ConvertFrom-Json } catch { continue }
    if (-not $obj -or -not (@($obj.PSObject.Properties | ForEach-Object { $_.Name }) -contains 'scripts') -or -not $obj.scripts) { continue }
    $lines = $text -split "`r?`n"
    foreach ($prop in $obj.scripts.PSObject.Properties) {
        $cmd = [string]$prop.Value
        # cmd.exe treats text inside double quotes literally, so most rules look only at the rest:
        # node -e "require('fs')..." is fine, eslint 'src/**' is not.
        $unquoted = [regex]::Replace($cmd, '"(?:\\.|[^"\\])*"', '""')
        $lineNo = 0
        for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match ('"' + [regex]::Escape($prop.Name) + '"\s*:')) { $lineNo = $i + 1; break } }
        foreach ($r in $scriptRules) {
            $subject = $unquoted
            if ($r.Id -eq 'npm-dollar-var') { $subject = $cmd }   # POSIX shells expand $VAR inside double quotes too
            if ($subject -match $r.Re) { Add-Finding $r.Id $r.Sev $pj $lineNo ("""$($prop.Name)"": $cmd  -- $($r.Msg)") $r.Fix }
        }
    }
}

# ---------------------------------------------------------------- code rules
$codeRules = @(
    # Node / TypeScript
    @{ Id = 'node-home-env'; Sev = 'warn'; Ext = 'js'; Re = 'process\.env\.HOME\b|process\.env\[[''"]HOME[''"]\]'; Fix = 'HOME is usually unset on Windows: use os.homedir().' },
    @{ Id = 'node-tmp-path'; Sev = 'warn'; Ext = 'js'; Re = '[''"`]/tmp(/|[''"`])'; Fix = 'Use os.tmpdir() (and path.join).' },
    @{ Id = 'node-url-pathname'; Sev = 'error'; Ext = 'js'; Re = 'import\.meta\.url\)?\s*\)?\s*\.pathname|new URL\([^)]*import\.meta\.url[^)]*\)\.pathname'; Fix = 'pathname is /C:/... on Windows: use fileURLToPath(import.meta.url) from node:url.' },
    @{ Id = 'node-spawn-shim'; Sev = 'error'; Ext = 'js'; Re = '\b(spawn|spawnSync|execFile|execFileSync)\(\s*[''"`](npm|npx|yarn|pnpm|tsc|eslint|prettier|jest|vitest|tsx|ts-node)[''"`]'; Fix = 'These are .cmd shims on Windows: spawn() gives ENOENT, and .cmd without shell:true gives EINVAL (Node 18.20.2+/20.12.2+). Use cross-spawn, or { shell: true } with fixed arguments.' },
    @{ Id = 'node-shell-cmd'; Sev = 'warn'; Ext = 'js'; Re = '\b(exec|execSync)\(\s*[''"`](rm |cp |mv |cat |grep |ls |mkdir -p|which |chmod |sed )'; Fix = 'exec runs cmd.exe on Windows: use fs APIs (fs.rmSync, fs.cpSync, fs.mkdirSync) instead of shell commands.' },
    @{ Id = 'node-symlink'; Sev = 'warn'; Ext = 'js'; Re = '\bsymlink(Sync)?\('; Fix = 'Symlinks need admin or Developer Mode on Windows; for directories pass type ''junction''.' },
    @{ Id = 'node-signal'; Sev = 'info'; Ext = 'js'; Re = 'process\.kill\([^)]*SIG(TERM|HUP|USR1|USR2|QUIT)'; Fix = 'On Windows a signal terminates the process at once (no handler runs) and does not kill its children: use tree-kill or taskkill /T for process trees.' },
    # Python
    @{ Id = 'py-unix-module'; Sev = 'error'; Ext = 'py'; Re = '^\s*(import|from)\s+(fcntl|termios|pwd|grp|resource|crypt|tty|pty|posix)\b'; Fix = 'Unix-only module: guard with if sys.platform != "win32", or use msvcrt / portalocker / getpass.getuser().' },
    @{ Id = 'py-unix-os'; Sev = 'error'; Ext = 'py'; Re = '\bos\.(fork|forkpty|getuid|geteuid|getgid|getegid|killpg|setsid|getpgid|setuid|chown|mkfifo|getloadavg)\('; Fix = 'Not available on Windows: guard with os.name == "posix", or use multiprocessing / psutil.' },
    @{ Id = 'py-unix-signal'; Sev = 'error'; Ext = 'py'; Re = '\bsignal\.(SIGKILL|SIGHUP|SIGALRM|SIGUSR1|SIGUSR2|SIGCHLD|SIGPIPE|SIGQUIT)\b|\bsignal\.alarm\('; Fix = 'This signal does not exist on Windows: guard with hasattr(signal, "SIGHUP") or sys.platform.' },
    @{ Id = 'py-asyncio-signal'; Sev = 'error'; Ext = 'py'; Re = '\.add_signal_handler\('; Fix = 'loop.add_signal_handler raises NotImplementedError on Windows: use signal.signal(signal.SIGINT, ...) instead.' },
    @{ Id = 'py-open-encoding'; Sev = 'warn'; Ext = 'py'; Re = '(?<![\w.])open\((?![^)]*encoding\s*=)(?![^)]*[''"][rwxa+]*b[rwxa+]*[''"])'; Fix = 'Text-mode open() uses the ANSI code page on Windows (cp1252, cp1251, ...): pass encoding="utf-8".' },
    @{ Id = 'py-path-text-encoding'; Sev = 'warn'; Ext = 'py'; Re = '\.(read_text|write_text)\((?![^)]*encoding\s*=)'; Fix = 'Pass encoding="utf-8" to read_text/write_text.' },
    @{ Id = 'py-subprocess-text'; Sev = 'warn'; Ext = 'py'; Re = '\b(text|universal_newlines)\s*=\s*True(?![^)]*encoding\s*=)'; Fix = 'text=True decodes with the ANSI code page on Windows: pass encoding="utf-8" (and errors="replace").' },
    @{ Id = 'py-shell-true'; Sev = 'info'; Ext = 'py'; Re = 'shell\s*=\s*True'; Fix = 'shell=True runs cmd.exe on Windows: POSIX syntax (|, ls, $VAR) fails. Pass a list and drop the shell.' },
    @{ Id = 'py-tmp-path'; Sev = 'warn'; Ext = 'py'; Re = '[''"]/tmp(/|[''"])'; Fix = 'Use tempfile.gettempdir() or tempfile.TemporaryDirectory().' },
    @{ Id = 'py-os-rename'; Sev = 'warn'; Ext = 'py'; Re = '\bos\.rename\('; Fix = 'os.rename raises FileExistsError on Windows when the target exists: use os.replace.' },
    @{ Id = 'py-home-env'; Sev = 'warn'; Ext = 'py'; Re = 'os\.environ\[[''"]HOME[''"]\]|os\.environ\.get\([''"]HOME[''"]|getenv\([''"]HOME[''"]'; Fix = 'HOME is often unset on Windows: use pathlib.Path.home().' },
    @{ Id = 'py-select-pipe'; Sev = 'info'; Ext = 'py'; Re = '\bselect\.(select|poll|epoll)\('; Fix = 'On Windows select() works only on sockets, and poll/epoll do not exist: use threads or asyncio.' },
    # Go / Rust
    @{ Id = 'go-unix-syscall'; Sev = 'warn'; Ext = 'go'; Re = '\bsyscall\.(Kill|Setsid|Getuid|Geteuid|SIGKILL|SIGTERM|SIGHUP|Flock)\b|golang\.org/x/sys/unix'; Fix = 'Unix-only: move it into a file with //go:build !windows, or use os.Process.Kill / os.Interrupt.' },
    @{ Id = 'go-sh-exec'; Sev = 'warn'; Ext = 'go'; Re = 'exec\.Command\(\s*"(sh|bash|/bin/sh|/bin/bash)"'; Fix = 'There is no sh on a default Windows machine: run the program directly, or use cmd /c on Windows.' },
    @{ Id = 'rs-unix-only'; Sev = 'warn'; Ext = 'rs'; Re = 'std::os::unix'; Fix = 'Guard with #[cfg(unix)] and add a #[cfg(windows)] branch (std::os::windows).' },
    @{ Id = 'rs-sh-exec'; Sev = 'warn'; Ext = 'rs'; Re = 'Command::new\(\s*"(sh|bash|/bin/sh)"'; Fix = 'There is no sh on a default Windows machine: run the program directly.' }
)
$extMap = @{
    '.js' = 'js'; '.mjs' = 'js'; '.cjs' = 'js'; '.jsx' = 'js'; '.ts' = 'js'; '.tsx' = 'js'; '.mts' = 'js'; '.cts' = 'js'
    '.py' = 'py'; '.go' = 'go'; '.rs' = 'rs'
}
foreach ($f in $files) {
    $ext = [IO.Path]::GetExtension($f).ToLowerInvariant()
    if (-not $extMap.ContainsKey($ext)) { continue }
    $kind = $extMap[$ext]
    $full = Join-Path $root $f
    if (-not (Test-Path -LiteralPath $full -PathType Leaf)) { continue }
    if ((Get-Item -LiteralPath $full).Length -gt ($MaxFileKB * 1KB)) { continue }
    $rules = @($codeRules | Where-Object { $_.Ext -eq $kind })
    $lines = [IO.File]::ReadAllLines($full)
    for ($i = 0; $i -lt $lines.Length; $i++) {
        $line = $lines[$i]
        $trim = $line.TrimStart()
        # -and and -or have equal precedence in PowerShell, so group explicitly.
        if (($kind -ne 'py' -and $trim.StartsWith('//')) -or ($kind -eq 'py' -and $trim.StartsWith('#'))) { continue }
        foreach ($r in $rules) {
            if ($line -match $r.Re) { Add-Finding $r.Id $r.Sev $f ($i + 1) $line $r.Fix }
        }
    }
}

# ---------------------------------------------------------------- build entry points and CI
foreach ($mk in @($files | Where-Object { $_ -match '(^|/)(GNU)?[Mm]akefile$' })) {
    Add-Finding 'makefile' 'info' $mk 0 'make is not installed on Windows by default' 'Keep the Makefile for Unix users, but make the main tasks reachable without make (npm scripts, a Node/Python task script, or just).'
}
$shellScripts = @($files | Where-Object { $_ -like '*.sh' -or $_ -like '*.bash' })
foreach ($sh in $shellScripts) {
    $base = $sh -replace '\.(sh|bash)$', ''
    $hasAlt = @($files | Where-Object { $_ -eq "$base.ps1" -or $_ -eq "$base.cmd" -or $_ -eq "$base.mjs" -or $_ -eq "$base.js" -or $_ -eq "$base.py" }).Count -gt 0
    if (-not $hasAlt) { Add-Finding 'sh-without-alternative' 'info' $sh 0 'bash script with no Windows counterpart' 'If users or CI run it on Windows, port it to Node/Python or add a .ps1 with the same name.' }
}
$workflows = @($files | Where-Object { $_ -match '^\.github/workflows/[^/]+\.ya?ml$' })
if ($workflows.Count -gt 0) {
    $mentionsWindows = $false
    foreach ($w in $workflows) {
        $full = Join-Path $root $w
        if ((Test-Path -LiteralPath $full) -and ([IO.File]::ReadAllText($full) -match 'windows-(latest|20\d\d|11-arm)')) { $mentionsWindows = $true }
    }
    if (-not $mentionsWindows) {
        Add-Finding 'ci-no-windows' 'warn' $workflows[0] 0 'no workflow runs on Windows' 'Add windows-latest to the job matrix; see the port-to-windows skill, assets/windows-ci.yml.'
    }
}

# ---------------------------------------------------------------- output
$order = @{ error = 0; warn = 1; info = 2 }
$sorted = @($findings | Sort-Object @{ e = { $order[$_.Severity] } }, File, Line, Rule)
if ($Json) {
    if ($sorted.Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject $sorted -Depth 3 }
} else {
    $kindText = 'folder walk'
    if ($isGit) { $kindText = 'git ls-files' }
    # Only the folder name: full paths would leak user names when output is pasted into issues.
    Write-Output "Scanned $($files.Count) files in $(Split-Path -Leaf $root) ($kindText)."
    foreach ($fi in $sorted) {
        $loc = $fi.File
        if ($fi.Line -gt 0) { $loc = "$($fi.File):$($fi.Line)" }
        Write-Output ('{0,-5} {1,-22} {2}' -f $fi.Severity.ToUpperInvariant(), $fi.Rule, $loc)
        Write-Output ('      {0}' -f $fi.Text)
        Write-Output ('      fix: {0}' -f $fi.Fix)
    }
    $e = @($sorted | Where-Object { $_.Severity -eq 'error' }).Count
    $w = @($sorted | Where-Object { $_.Severity -eq 'warn' }).Count
    $n = @($sorted | Where-Object { $_.Severity -eq 'info' }).Count
    Write-Output "Summary: $e error, $w warn, $n info"
}

if ($FailOnSeverity -ne 'none') {
    $limit = $order[$FailOnSeverity]
    if (@($sorted | Where-Object { $order[$_.Severity] -le $limit }).Count -gt 0) { exit 1 }
}
exit 0
