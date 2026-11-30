<#
.SYNOPSIS
Read-only health check of a Windows machine for coding agents: shells, execution policy, encodings,
Python, Node, git, long paths, PATH and package managers. Prints PASS/WARN/FAIL with a fix for each.

.DESCRIPTION
Changes nothing and installs nothing. Starts a few programs to ask for their versions (python, py,
node, npm, git, winget, vswhere). User names in paths are replaced with <user> and your profile
folder with ~, so the output can be pasted into an issue.

Exit code: 0 when there is no FAIL, 1 otherwise.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File doctor.ps1

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File doctor.ps1 -Json
#>
[CmdletBinding()]
param(
    [switch]$Json,
    # Skip checks that start other programs (python, npm, winget, vswhere).
    [switch]$Quick,
    # Show real user names and paths.
    [switch]$NoRedact
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'doctor.ps1 checks native Windows; this is not Windows.'
    exit 2
}

$results = New-Object System.Collections.Generic.List[object]
function Add-Check {
    param([string]$Status, [string]$Check, [string]$Detail, [string]$Fix = '')
    $results.Add([pscustomobject]@{ Status = $Status; Check = $Check; Detail = (Hide-Private $Detail); Fix = (Hide-Private $Fix) })
}

$profileDir = $env:USERPROFILE
function Hide-Private {
    param([string]$Text)
    if ($NoRedact -or -not $Text) { return $Text }
    $t = $Text
    if ($profileDir) {
        # git prints C:/Users/... with forward slashes; replace both spellings, ignoring case.
        foreach ($form in @($profileDir, $profileDir.Replace('\', '/'))) {
            $t = [regex]::Replace($t, [regex]::Escape($form), '~', 'IgnoreCase')
        }
    }
    $t = [regex]::Replace($t, '(?i)([A-Z]:[\\/]Users[\\/])(?!Public[\\/]|Default[\\/]|All Users[\\/])[^\\/;"]+', '$1<user>')
    $t = [regex]::Replace($t, '(?i)(/[a-z]/Users/)[^/;"]+', '$1<user>')
    return $t
}

function Get-App {
    param([string]$Name)
    return @(Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue)
}

function Invoke-Quiet {
    # Runs a program, returns trimmed stdout (UTF-8) or $null. Never throws.
    param([string]$File, [string[]]$Arguments, [int]$TimeoutMs = 15000, [string]$WorkingDirectory = '')
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = $File
        if ($WorkingDirectory) { $psi.WorkingDirectory = $WorkingDirectory }
        $psi.Arguments = ($Arguments | ForEach-Object { if ($_ -match '\s') { '"' + $_ + '"' } else { $_ } }) -join ' '
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding $false
        $p = [Diagnostics.Process]::Start($psi)
        $out = $p.StandardOutput.ReadToEndAsync()
        $null = $p.StandardError.ReadToEndAsync()
        if (-not $p.WaitForExit($TimeoutMs)) { try { $p.Kill() } catch { }; return $null }
        $script:lastExit = $p.ExitCode
        return $out.Result.Trim()
    } catch { return $null }
}

function Test-StoreAlias {
    param([string]$Path)
    return ($Path -and $Path -like '*\Microsoft\WindowsApps\*')
}

# --- System -------------------------------------------------------------------------------
$cv = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion' -ErrorAction SilentlyContinue
$osText = [Environment]::OSVersion.Version.ToString()
if ($cv) {
    $display = ''
    if (@($cv.PSObject.Properties | ForEach-Object { $_.Name }) -contains 'DisplayVersion') { $display = " $($cv.DisplayVersion)" }
    $product = [string]$cv.ProductName
    if ([int]$cv.CurrentBuild -ge 22000) { $product = $product -replace 'Windows 10', 'Windows 11' }
    $osText = "$product$display (build $($cv.CurrentBuild))"
}
Add-Check 'INFO' 'Windows' $osText

$principal = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Add-Check 'INFO' 'Account' 'running elevated (admin)' 'Avoid installing or changing system settings without the user asking.'
} else {
    Add-Check 'INFO' 'Account' 'not admin' 'Use per-user installs (winget --scope user, scoop). Never trigger UAC prompts.'
}
$userName = [Environment]::UserName
if ($userName -match '[^\x20-\x7E]' -or $userName -match ' ') {
    Add-Check 'WARN' 'User name' 'contains spaces or non-ASCII letters' 'Quote every path; some build tools break on such profile paths. Keep projects in a short ASCII path like C:\src.'
}

# --- PowerShell -----------------------------------------------------------------------------
Add-Check 'PASS' 'PowerShell' ("{0} {1}" -f $(if ($PSVersionTable.PSEdition -eq 'Desktop') { 'Windows PowerShell' } else { 'PowerShell' }), $PSVersionTable.PSVersion)
$pwsh = Get-App 'pwsh.exe' | Select-Object -First 1
if ($pwsh) {
    Add-Check 'PASS' 'PowerShell 7 (pwsh)' ("installed: " + (Get-Item -LiteralPath $pwsh.Source).VersionInfo.ProductVersion)
} else {
    Add-Check 'INFO' 'PowerShell 7 (pwsh)' 'not installed' 'Fine: write commands for Windows PowerShell 5.1 (no && or ||; see windows-shell).'
}

$policies = @{}
foreach ($row in (Get-ExecutionPolicy -List)) { $policies[[string]$row.Scope] = [string]$row.ExecutionPolicy }
$effective = 'Restricted'
foreach ($scope in @('MachinePolicy', 'UserPolicy', 'CurrentUser', 'LocalMachine')) {
    if ($policies.ContainsKey($scope) -and $policies[$scope] -ne 'Undefined') { $effective = $policies[$scope]; break }
}
if ($effective -in @('Restricted', 'AllSigned')) {
    Add-Check 'WARN' 'Execution policy' "new shells use '$effective': .ps1 files and npm.ps1 or venv Activate.ps1 will not run" 'One run: powershell -ExecutionPolicy Bypass -File x.ps1. Lasting (ask the user): Set-ExecutionPolicy -Scope CurrentUser RemoteSigned'
} else {
    Add-Check 'PASS' 'Execution policy' "new shells use '$effective'"
}

# --- Encoding -------------------------------------------------------------------------------
$nls = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage' -ErrorAction SilentlyContinue
if ($nls) {
    if ([string]$nls.ACP -eq '65001') {
        Add-Check 'PASS' 'Code pages' 'system-wide UTF-8 (ANSI and OEM 65001)'
    } else {
        Add-Check 'WARN' 'Code pages' "ANSI $($nls.ACP), OEM $($nls.OEMCP): captured Python/console output is not UTF-8" 'Per session: set PYTHONUTF8=1 and the console to UTF-8 (windows-encoding: Enable-Utf8Session.ps1).'
    }
}

# --- Shells ---------------------------------------------------------------------------------
$gitExe = Get-App 'git.exe' | Select-Object -First 1
$gitBash = $null
if ($gitExe) {
    $dir = Split-Path -Parent $gitExe.Source
    for ($i = 0; $i -lt 3 -and $dir; $i++) {
        $c = Join-Path $dir 'bin\bash.exe'
        if (Test-Path -LiteralPath $c) { $gitBash = $c; break }
        $dir = Split-Path -Parent $dir
    }
}
$bash = Get-App 'bash.exe' | Select-Object -First 1
if ($bash -and ($bash.Source -like '*\System32\bash.exe' -or (Test-StoreAlias $bash.Source))) {
    $fix = 'Call Git Bash by full path'
    if ($gitBash) { $fix += ": `"$gitBash`"" }
    Add-Check 'WARN' 'bash on PATH' "'bash' starts WSL ($($bash.Source)), not Git Bash" $fix
} elseif ($bash) {
    Add-Check 'PASS' 'bash on PATH' $bash.Source
} elseif ($gitBash) {
    Add-Check 'INFO' 'bash on PATH' 'not on PATH' "Git Bash is at `"$gitBash`""
}

# --- Python ---------------------------------------------------------------------------------
$pythons = Get-App 'python.exe'
$realPython = $pythons | Where-Object { -not (Test-StoreAlias $_.Source) } | Select-Object -First 1
$firstPython = $pythons | Select-Object -First 1
if (-not $firstPython) {
    Add-Check 'WARN' 'python' 'not found' 'Install per-user from python.org or: winget install -e --id Python.Python.3.12 --scope user (ask the user first).'
} elseif (Test-StoreAlias $firstPython.Source) {
    $detail = 'resolves to the Microsoft Store alias, which exits with 9009 instead of running Python'
    if ($realPython) { $detail += "; a real one is later on PATH: $($realPython.Source)" }
    Add-Check 'FAIL' 'python' $detail 'Use the py launcher (py -3), or turn off the alias in Settings > Apps > App execution aliases (user decision).'
} else {
    $ver = $null
    if (-not $Quick) { $ver = Invoke-Quiet $realPython.Source @('--version') }
    Add-Check 'PASS' 'python' ("$ver at $($realPython.Source)").Trim()
}
$py3 = Get-App 'python3.exe' | Select-Object -First 1
if ($py3 -and (Test-StoreAlias $py3.Source)) {
    Add-Check 'WARN' 'python3' 'is the Microsoft Store alias (exit code 9009), not a real Python' 'Write python or py -3 on Windows, never python3.'
}
$pyLauncher = Get-App 'py.exe' | Select-Object -First 1
if ($pyLauncher -and -not $Quick) {
    $list = Invoke-Quiet $pyLauncher.Source @('-0p')
    if ($list) {
        $versions = @($list -split "`r?`n" | ForEach-Object { ($_ -replace '^\s*-V:', '').Trim() -replace '\s+.*$', '' } | Where-Object { $_ })
        Add-Check 'PASS' 'py launcher' ("installs: " + ($versions -join ', '))
    }
} elseif (-not $pyLauncher) {
    Add-Check 'INFO' 'py launcher' 'not installed' 'The python.org installer adds py.exe, which picks versions reliably (py -3.12).'
}
if ($realPython -and -not $Quick) {
    $enc = Invoke-Quiet $realPython.Source @('-c', 'import sys; print(sys.stdout.encoding)')
    if ($enc -and $enc.ToLowerInvariant() -in @('utf-8', 'utf8')) {
        Add-Check 'PASS' 'Python output encoding' 'captured print() uses utf-8'
    } elseif ($enc) {
        Add-Check 'WARN' 'Python output encoding' "captured print() uses $enc; non-ASCII output raises UnicodeEncodeError" 'Set $env:PYTHONUTF8 = ''1'' or run python -X utf8.'
    }
}

# --- Node -----------------------------------------------------------------------------------
$node = Get-App 'node.exe' | Select-Object -First 1
if ($node) {
    $nodeVer = (Get-Item -LiteralPath $node.Source).VersionInfo.ProductVersion
    $major = 0
    if ($nodeVer -match '^(\d+)') { $major = [int]$Matches[1] }
    $eol = @{ 14 = '2023-04-30'; 16 = '2023-09-11'; 18 = '2025-04-30'; 20 = '2026-04-30' }
    if ($major -lt 22) {
        $when = 'reached end of life'
        if ($eol.ContainsKey($major)) { $when = "ended $($eol[$major])" }
        Add-Check 'WARN' 'node' "v$nodeVer is end-of-life (Node $major $when)" 'Upgrade to an LTS (22 or 24): winget upgrade -e --id OpenJS.NodeJS.LTS, or a user-level manager such as fnm (ask the user first).'
    } else {
        Add-Check 'PASS' 'node' "v$nodeVer"
    }
    $npm = @(Get-Command npm -ErrorAction SilentlyContinue)
    if ($npm.Count -gt 0) {
        $first = $npm[0]
        $kind = [IO.Path]::GetExtension([string]$first.Source).ToLowerInvariant()
        if ($kind -eq '.ps1' -and $effective -in @('Restricted', 'AllSigned')) {
            Add-Check 'FAIL' 'npm shim' 'PowerShell picks npm.ps1, which the execution policy blocks' 'Call npm.cmd (and npx.cmd) explicitly, or see Execution policy above.'
        } else {
            Add-Check 'INFO' 'npm shim' "npm is a $kind shim: spawn('npm') from Node needs shell: true (or cross-spawn)"
        }
    }
    $npmCmd = Get-App 'npm.cmd' | Select-Object -First 1
    if ($npmCmd -and -not $Quick) {
        $prefix = Invoke-Quiet $env:ComSpec @('/d', '/c', 'npm', 'config', 'get', 'prefix')
        if ($prefix) {
            $onPath = @($env:Path.Split(';') | Where-Object { $_.TrimEnd('\') -ieq $prefix.TrimEnd('\') }).Count -gt 0
            if ($onPath) { Add-Check 'PASS' 'npm global bin' "$prefix is on PATH" }
            else { Add-Check 'WARN' 'npm global bin' "$prefix is not on PATH: globally installed CLIs will not be found" 'Add it to the user PATH with Add-UserPath.ps1 (ask the user first).' }
        }
    }
} else {
    Add-Check 'INFO' 'node' 'not installed'
}

# --- git ------------------------------------------------------------------------------------
if ($gitExe) {
    $gv = (Invoke-Quiet $gitExe.Source @('--version')) -replace '^git version\s*', ''
    Add-Check 'PASS' 'git' $gv
    # Machine-level values (system + global), i.e. what a new clone gets; run outside any repository.
    $neutral = $env:SystemRoot
    $autocrlf = Invoke-Quiet $gitExe.Source @('config', '--show-origin', '--get', 'core.autocrlf') -WorkingDirectory $neutral
    if ($autocrlf -match 'true$') {
        $origin = ($autocrlf -split "`t")[0] -replace '^file:', ''
        Add-Check 'WARN' 'git core.autocrlf' "true (set in $origin)" 'New clones get CRLF files; shell scripts then fail in WSL, Docker and CI. Commit a .gitattributes (port-to-windows).'
    } elseif ($autocrlf) {
        Add-Check 'PASS' 'git core.autocrlf' (($autocrlf -split "`t")[-1])
    }
    $longpaths = Invoke-Quiet $gitExe.Source @('config', '--get', 'core.longpaths') -WorkingDirectory $neutral
    if ("$longpaths" -ne 'true') {
        Add-Check 'WARN' 'git core.longpaths' 'not set: git skips paths over 260 characters and still exits 0' 'git config core.longpaths true in the repository; --global only with the user''s consent.'
    } else {
        Add-Check 'PASS' 'git core.longpaths' 'true'
    }
    $symlinks = Invoke-Quiet $gitExe.Source @('config', '--get', 'core.symlinks') -WorkingDirectory $neutral
    if ("$symlinks" -ne 'true') { Add-Check 'INFO' 'git core.symlinks' 'false: repository symlinks are checked out as text files' }
} else {
    Add-Check 'WARN' 'git' 'not found' 'winget install -e --id Git.Git (ask the user first).'
}

# --- File system ----------------------------------------------------------------------------
$fs = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name LongPathsEnabled -ErrorAction SilentlyContinue
if ($fs -and $fs.LongPathsEnabled -eq 1) {
    Add-Check 'PASS' 'Long paths (OS)' 'LongPathsEnabled = 1'
} else {
    Add-Check 'WARN' 'Long paths (OS)' 'LongPathsEnabled is off: many tools fail beyond 260 characters' 'Needs admin, so the user decides: Set-ItemProperty HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem LongPathsEnabled 1'
}
$dev = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -ErrorAction SilentlyContinue
$devOn = $dev -and (@($dev.PSObject.Properties | ForEach-Object { $_.Name }) -contains 'AllowDevelopmentWithoutDevLicense') -and $dev.AllowDevelopmentWithoutDevLicense -eq 1
if ($devOn) { Add-Check 'PASS' 'Developer Mode' 'on: symlinks work without admin' }
else { Add-Check 'INFO' 'Developer Mode' 'off: creating symlinks needs admin; use junctions for folders' }

# --- Package managers -----------------------------------------------------------------------
$pm = @()
if (Get-App 'winget.exe') { $pm += 'winget' }
if (Get-App 'scoop.cmd') { $pm += 'scoop' } elseif (Get-App 'scoop.ps1') { $pm += 'scoop' }
if (Get-App 'choco.exe') { $pm += 'choco (needs admin by default)' }
if ($pm.Count -gt 0) { Add-Check 'INFO' 'Package managers' ($pm -join ', ') }
else { Add-Check 'INFO' 'Package managers' 'none found' 'winget ships with Windows 10 1809+ via App Installer.' }

if (-not $Quick) {
    $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
    $vc = $null
    if (${env:ProgramFiles(x86)} -and (Test-Path -LiteralPath $vswhere)) {
        $vc = Invoke-Quiet $vswhere @('-products', '*', '-requires', 'Microsoft.VisualStudio.Component.VC.Tools.x86.x64', '-property', 'installationPath')
    }
    if ($vc) { Add-Check 'PASS' 'C++ build tools' 'MSVC found (native npm and pip packages can compile)' }
    else { Add-Check 'INFO' 'C++ build tools' 'MSVC not found: packages without prebuilt binaries will fail to build' 'Prefer versions with prebuilt wheels or binaries. Installing Build Tools needs admin; the user decides.' }
}

# --- PATH -----------------------------------------------------------------------------------
$entries = @($env:Path.Split(';') | Where-Object { $_ -ne '' })
$seen = @{}
$dupes = New-Object System.Collections.Generic.List[string]
$missing = New-Object System.Collections.Generic.List[string]
foreach ($e in $entries) {
    $expanded = [Environment]::ExpandEnvironmentVariables($e).TrimEnd('\')
    $k = $expanded.ToLowerInvariant()
    if ($seen.ContainsKey($k)) { if (-not $dupes.Contains($expanded)) { $dupes.Add($expanded) } } else { $seen[$k] = $true }
    if (-not (Test-Path -LiteralPath $expanded)) { $missing.Add($expanded) }
}
if ($missing.Count -gt 0) {
    Add-Check 'WARN' 'PATH missing folders' ("$($missing.Count): " + (($missing | Select-Object -First 3) -join '; ')) 'Harmless but slows lookups; the user can remove them in System Properties > Environment Variables.'
}
if ($dupes.Count -gt 0) { Add-Check 'INFO' 'PATH duplicates' ("$($dupes.Count) duplicate entries") }
$userPath = [Environment]::GetEnvironmentVariable('Path', 'User')
if ($userPath -and $userPath.Length -gt 1024) {
    Add-Check 'WARN' 'User PATH length' "$($userPath.Length) characters" 'Never use setx PATH: it truncates to 1024 characters. Use Add-UserPath.ps1.'
} else {
    Add-Check 'INFO' 'User PATH' 'edit with Add-UserPath.ps1, never with setx (it truncates to 1024 characters)'
}

# --- Output ---------------------------------------------------------------------------------
$fails = @($results | Where-Object { $_.Status -eq 'FAIL' }).Count
$warns = @($results | Where-Object { $_.Status -eq 'WARN' }).Count
$passes = @($results | Where-Object { $_.Status -eq 'PASS' }).Count
if ($Json) {
    ConvertTo-Json -InputObject $results.ToArray() -Depth 3
} else {
    Write-Output 'windows-agent-skills doctor (read-only)'
    foreach ($r in $results) {
        Write-Output ('{0,-4}  {1,-24} {2}' -f $r.Status, $r.Check, $r.Detail)
        if ($r.Fix -and $r.Status -ne 'PASS') { Write-Output ('      {0,-24} fix: {1}' -f '', $r.Fix) }
    }
    Write-Output ("Summary: {0} PASS, {1} WARN, {2} FAIL" -f $passes, $warns, $fails)
}
if ($fails -gt 0) { exit 1 }
exit 0
