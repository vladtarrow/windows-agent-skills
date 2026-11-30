# Tests for skills/port-to-windows. ASCII only.

$scanner = Get-ScriptPath 'port-to-windows' 'Find-PosixAssumptions.ps1'
$fixture = Join-Path (Join-Path $PSScriptRoot 'fixtures') 'posix-repo'

function Copy-Fixture {
    $d = New-TestDir 'port'
    Copy-Item -Path (Join-Path $fixture '*') -Destination $d -Recurse -Force
    Copy-Item -LiteralPath (Join-Path $fixture '.github') -Destination $d -Recurse -Force
    return $d
}

function New-FixtureRepo {
    # A git copy of the fixture plus index entries that cannot exist on a Windows disk.
    $d = Copy-Fixture
    Write-Utf8File (Join-Path (Join-Path $d 'scripts') 'ci.sh') "echo hi`r`necho there`r`n"
    Write-Utf8File (Join-Path $d 'build.cmd') "@echo off`necho build`n"
    $null = & git -C $d init -q
    $null = & git -C $d -c core.autocrlf=false add -A
    $blob = ('x' | & git -C $d hash-object -w --stdin)
    foreach ($n in @('docs/aux.md', 'notes/a:b.md', 'readme.md')) {
        & git -C $d -c core.protectNTFS=false update-index --add --cacheinfo "100644,$blob,$n"
    }
    & git -C $d update-index --add --cacheinfo "120000,$blob,link-to-assets"
    return $d
}

function Get-RuleIds { param($Findings) return @($Findings | ForEach-Object { $_.Rule } | Sort-Object -Unique) }

$expectedFixtureRules = @(
    'name-reserved', 'name-invalid-char', 'name-case-collision', 'git-symlink', 'no-gitattributes-eol', 'sh-crlf', 'bat-lf',
    'npm-rm', 'npm-env-prefix', 'npm-single-quotes', 'npm-shell-script', 'npm-background-amp', 'npm-mkdir-p', 'npm-cp-mv',
    'node-url-pathname', 'node-home-env', 'node-tmp-path', 'node-spawn-shim',
    'py-unix-module', 'py-unix-signal', 'py-open-encoding', 'py-os-rename', 'py-subprocess-text', 'py-shell-true',
    'makefile', 'sh-without-alternative', 'ci-no-windows')

Test 'Find-PosixAssumptions finds every planted problem in the fixture repository' {
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue
    if (-not $git) { Skip-Test 'needs git' }
    $d = New-FixtureRepo
    $f = @(& $scanner -Path $d -Json | ConvertFrom-Json | ForEach-Object { $_ })
    $ids = Get-RuleIds $f
    $missing = @($expectedFixtureRules | Where-Object { $ids -notcontains $_ })
    Assert-Equal '' ($missing -join ',') 'rules not reported'
    $testScript = @($f | Where-Object { $_.Text -like '*"test": node --test*' })
    Assert-Equal 0 $testScript.Count 'the portable "test" script must not be flagged'
    $collision = @($f | Where-Object { $_.Rule -eq 'name-case-collision' })
    Assert-Match 'readme.md vs README.md|README.md vs readme.md' $collision[0].Text
}

Test 'Find-PosixAssumptions reports lines and fixes, sorted by severity' {
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue
    if (-not $git) { Skip-Test 'needs git' }
    $d = New-FixtureRepo
    $f = @(& $scanner -Path $d -Json | ConvertFrom-Json | ForEach-Object { $_ })
    $rm = @($f | Where-Object { $_.Rule -eq 'npm-rm' })[0]
    Assert-Equal 'package.json' $rm.File
    Assert-Equal 6 $rm.Line
    Assert-Match 'rmSync' $rm.Fix
    $pathname = @($f | Where-Object { $_.Rule -eq 'node-url-pathname' })[0]
    Assert-Equal 'src/paths.mjs:4' "$($pathname.File):$($pathname.Line)"
    $sev = @($f | ForEach-Object { $_.Severity })
    $firstWarn = [array]::IndexOf($sev, 'warn')
    $lastError = [array]::LastIndexOf($sev, 'error')
    Assert-True ($lastError -lt $firstWarn) 'errors must come before warnings'
    $text = & $scanner -Path $d
    Assert-Match 'Summary: \d+ error, \d+ warn, \d+ info' $text
}

Test 'Find-PosixAssumptions works on a plain folder and gates with -FailOnSeverity' {
    $d = Copy-Fixture
    $f = @(& $scanner -Path $d -Json | ConvertFrom-Json | ForEach-Object { $_ })
    Assert-True (@($f | Where-Object { $_.Rule -eq 'npm-rm' }).Count -eq 1) 'folder walk finds npm-rm'
    $null = & $scanner -Path $d -FailOnSeverity error
    Assert-Equal 1 $LASTEXITCODE
    $clean = New-TestDir 'clean'
    Write-Utf8File (Join-Path $clean 'package.json') '{"name":"ok","scripts":{"test":"node --test","clean":"node -e \"require(''fs'').rmSync(''dist'',{recursive:true,force:true})\""}}'
    Write-Utf8File (Join-Path $clean '.gitattributes') "* text=auto eol=lf`n"
    $null = & $scanner -Path $clean -FailOnSeverity error
    Assert-Equal 0 $LASTEXITCODE
}

Test 'this repository passes its own scanner without errors' {
    $f = @(& $scanner -Path $script:RepoRoot -ExcludeDir @('.git', 'fixtures', 'node_modules') -Json | ConvertFrom-Json | ForEach-Object { $_ })
    $errors = @($f | Where-Object { $_.Severity -eq 'error' })
    Assert-Equal 0 $errors.Count (($errors | ForEach-Object { "$($_.Rule) $($_.File):$($_.Line)" }) -join '; ')
}

Test 'documented npm script replacements work through npm run (cmd.exe)' -WindowsOnly {
    $npm = Get-Command npm.cmd -CommandType Application -ErrorAction SilentlyContinue
    if (-not $npm) { Skip-Test 'needs npm' }
    $d = New-TestDir 'npmrun'
    $null = New-Item -ItemType Directory (Join-Path $d 'assets')
    Write-Utf8File (Join-Path (Join-Path $d 'assets') 'logo.txt') 'logo'
    $null = New-Item -ItemType Directory (Join-Path $d 'dist')
    $pkg = @'
{
  "name": "npmrun",
  "version": "1.0.0",
  "scripts": {
    "clean": "node -e \"require('fs').rmSync('dist', { recursive: true, force: true })\"",
    "prepare-dirs": "node -e \"require('fs').mkdirSync('dist/assets', { recursive: true })\"",
    "copy": "node -e \"require('fs').cpSync('assets', 'dist/assets', { recursive: true })\"",
    "posix-clean": "rm -rf dist"
  }
}
'@
    Write-Utf8File (Join-Path $d 'package.json') $pkg
    $env1 = @{ PATH = (($env:PATH.Split(';') | Where-Object { $_ -notmatch '\\Git\\usr\\bin' }) -join ';') }
    $r = Invoke-Process -FilePath $env:ComSpec -RawArguments '/d /s /c "npm run clean && npm run prepare-dirs && npm run copy"' -WorkingDirectory $d -Environment $env1
    Assert-Equal 0 $r.ExitCode $r.StdErr
    Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path (Join-Path $d 'dist') 'assets') 'logo.txt')) 'copy result'
    $r2 = Invoke-Process -FilePath $env:ComSpec -RawArguments '/d /s /c "npm run posix-clean"' -WorkingDirectory $d -Environment $env1
    Assert-True ($r2.ExitCode -ne 0) 'rm -rf must fail in cmd.exe without Git usr\bin on PATH'
}

Test 'Node path, import and spawn facts from the skill' -WindowsOnly {
    $node = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $node) { Skip-Test 'needs node' }
    $d = New-TestDir 'node'
    $mod = Join-Path $d 'mod.mjs'
    Write-Utf8File $mod "export default 42;`n"
    $probe = Join-Path $d 'probe.mjs'
    $js = @'
import { fileURLToPath, pathToFileURL } from 'node:url';
import { spawnSync } from 'node:child_process';
const out = {};
out.pathname = new URL('.', import.meta.url).pathname;
out.fileURLToPath = fileURLToPath(new URL('.', import.meta.url));
try { await import(process.argv[2]); out.rawImport = 'ok'; } catch (e) { out.rawImport = e.code; }
out.urlImport = (await import(pathToFileURL(process.argv[2]).href)).default;
const a = spawnSync('npm', ['--version']); out.spawnNpm = a.error ? a.error.code : 'ok';
try { const b = spawnSync('npm.cmd', ['--version']); out.spawnNpmCmd = b.error ? b.error.code : 'ok'; } catch (e) { out.spawnNpmCmd = e.code; }
const c = spawnSync('npm', ['--version'], { shell: true }); out.spawnShell = c.status;
out.node = process.versions.node;
console.log(JSON.stringify(out));
'@
    Write-Utf8File $probe $js
    $r = Invoke-Process -FilePath $node.Source -ArgumentList @($probe, $mod) -WorkingDirectory $d
    Assert-Equal 0 $r.ExitCode $r.StdErr
    $o = $r.StdOut | ConvertFrom-Json
    Assert-Match '^/[A-Za-z]:/' $o.pathname 'pathname has a leading slash before the drive'
    Assert-Match '^[A-Za-z]:\\' $o.fileURLToPath 'fileURLToPath gives a Windows path'
    Assert-Equal 'ERR_UNSUPPORTED_ESM_URL_SCHEME' $o.rawImport
    Assert-Equal 42 $o.urlImport
    Assert-Equal 'ENOENT' $o.spawnNpm
    Assert-Equal 0 $o.spawnShell 'spawn with shell: true works'
    $v = [version]($o.node -replace '[^\d.].*$', '')
    $patched = ($v.Major -eq 18 -and $v -ge [version]'18.20.2') -or ($v.Major -eq 20 -and $v -ge [version]'20.12.2') -or ($v.Major -ge 21)
    if ($patched) { Assert-Equal 'EINVAL' $o.spawnNpmCmd "Node $($o.node) should refuse .cmd without shell" }
    else { Assert-Equal 'ok' $o.spawnNpmCmd "Node $($o.node) predates the .cmd fix" }
}

Test 'SIGTERM handlers do not run on Windows' -WindowsOnly {
    $node = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $node) { Skip-Test 'needs node' }
    $d = New-TestDir 'sig'
    $marker = Join-Path $d 'handler-ran.txt'
    $js = @"
const { spawn } = require('node:child_process');
const fs = require('node:fs');
const child = spawn(process.execPath, ['-e', "process.on('SIGTERM', () => { require('fs').writeFileSync(String.raw``$marker``, 'x'); process.exit(0); }); setTimeout(() => {}, 20000);"]);
setTimeout(() => { process.kill(child.pid, 'SIGTERM'); }, 1500);
child.on('exit', (code, signal) => { console.log(JSON.stringify({ code, signal, handlerRan: fs.existsSync(String.raw``$marker``) })); });
"@
    $probe = Join-Path $d 'sig.js'
    Write-Utf8File $probe $js
    $r = Invoke-Process -FilePath $node.Source -ArgumentList @($probe) -WorkingDirectory $d
    $o = $r.StdOut | ConvertFrom-Json
    Assert-True (-not $o.handlerRan) 'the SIGTERM handler must not run on Windows'
}

Test 'Python facts from the skill hold on Windows' -WindowsOnly {
    $py = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
    if (-not $py) { Skip-Test 'needs python' }
    $d = New-TestDir 'py'
    $code = @'
import asyncio, json, locale, os, shutil, signal, stat, sys, tempfile
out = {}
try:
    import fcntl  # noqa
    out['fcntl'] = 'ok'
except ImportError as e:
    out['fcntl'] = type(e).__name__
out['SIGKILL'] = hasattr(signal, 'SIGKILL')
d = sys.argv[1]
a, b = os.path.join(d, 'a.txt'), os.path.join(d, 'b.txt')
for p in (a, b):
    with open(p, 'w', encoding='utf-8') as f:
        f.write('x')
try:
    os.rename(a, b); out['rename'] = 'ok'
except OSError as e:
    out['rename'] = type(e).__name__
os.replace(a, b); out['replace'] = 'ok'
t = tempfile.NamedTemporaryFile(dir=d)
try:
    open(t.name).close(); out['reopen'] = 'ok'
except OSError as e:
    out['reopen'] = type(e).__name__
t.close()
tree = os.path.join(d, 'tree'); os.mkdir(tree)
ro = os.path.join(tree, 'ro.txt')
with open(ro, 'w', encoding='utf-8') as f:
    f.write('x')
os.chmod(ro, stat.S_IREAD)
try:
    shutil.rmtree(tree); out['rmtree'] = 'ok'
except OSError as e:
    out['rmtree'] = type(e).__name__
os.chmod(ro, stat.S_IWRITE | stat.S_IREAD); shutil.rmtree(tree)
loop = asyncio.new_event_loop()
try:
    loop.add_signal_handler(signal.SIGINT, lambda: None); out['add_signal_handler'] = 'ok'
except NotImplementedError:
    out['add_signal_handler'] = 'NotImplementedError'
finally:
    loop.close()
out['default_encoding'] = locale.getpreferredencoding(False)
print(json.dumps(out))
'@
    $script = Join-Path $d 'facts.py'
    Write-Utf8File $script $code
    $r = Invoke-Process -FilePath $py.Source -ArgumentList @($script, $d) -Environment @{ PYTHONUTF8 = $null }
    Assert-Equal 0 $r.ExitCode $r.StdErr
    $o = $r.StdOut | ConvertFrom-Json
    Assert-Equal 'ModuleNotFoundError' $o.fcntl
    Assert-True (-not $o.SIGKILL) 'signal.SIGKILL must be missing on Windows'
    Assert-Equal 'FileExistsError' $o.rename
    Assert-Equal 'ok' $o.replace
    Assert-Equal 'PermissionError' $o.reopen
    Assert-Equal 'PermissionError' $o.rmtree
    Assert-Equal 'NotImplementedError' $o.add_signal_handler
    Assert-NotMatch '(?i)^utf-?8$' $o.default_encoding 'default text encoding is the ANSI code page'
}

Test 'core.autocrlf=true checks out CRLF unless .gitattributes says eol=lf' -WindowsOnly {
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue
    if (-not $git) { Skip-Test 'needs git' }
    $base = New-TestDir 'eol'
    $src = Join-Path $base 'src'
    $null = New-Item -ItemType Directory $src
    Write-Utf8File (Join-Path $src 'run.sh') "echo one`necho two`n"
    $null = & git -C $src init -q
    $null = & git -C $src -c core.autocrlf=false add run.sh
    $null = & git -C $src -c user.name=t -c user.email=t@example.com commit -qm one
    $c1 = Join-Path $base 'c1'
    $null = & git -c core.autocrlf=true clone -q $src $c1 2>$null
    $bytes1 = [IO.File]::ReadAllBytes((Join-Path $c1 'run.sh'))
    Assert-True ([array]::IndexOf($bytes1, [byte]13) -ge 0) 'without .gitattributes the clone gets CRLF'
    Write-Utf8File (Join-Path $src '.gitattributes') "* text=auto eol=lf`n"
    $null = & git -C $src -c core.autocrlf=false add .gitattributes
    $null = & git -C $src -c user.name=t -c user.email=t@example.com commit -qm two
    $c2 = Join-Path $base 'c2'
    $null = & git -c core.autocrlf=true clone -q $src $c2 2>$null
    $bytes2 = [IO.File]::ReadAllBytes((Join-Path $c2 'run.sh'))
    Assert-True ([array]::IndexOf($bytes2, [byte]13) -lt 0) 'with eol=lf the clone keeps LF'
}

Test 'a CRLF shell script runs in Git Bash' -WindowsOnly {
    $bash = Get-GitBash
    if (-not $bash) { Skip-Test 'needs Git Bash' }
    $d = New-TestDir 'crlfgb'
    $sh = Join-Path $d 'crlf.sh'
    [IO.File]::WriteAllText($sh, "echo one`r`necho two`r`n")
    $r = Invoke-Process -FilePath $bash -ArgumentList @(($sh -replace '\\', '/'))
    Assert-Equal 0 $r.ExitCode $r.StdErr
    Assert-Equal "one`ntwo" (($r.StdOut -replace "`r", '').Trim())
}

Test 'a CRLF shell script fails in bash on Linux' {
    if (Test-OnWindows) { Skip-Test 'Linux/macOS only' }
    $bash = Get-Command bash -ErrorAction SilentlyContinue
    if (-not $bash) { Skip-Test 'needs bash' }
    $d = New-TestDir 'crlflx'
    $sh = Join-Path $d 'crlf.sh'
    [IO.File]::WriteAllText($sh, "echo one`r`ncd /tmp`r`n")
    $r = Invoke-Process -FilePath $bash.Source -ArgumentList @($sh)
    Assert-Match "\`$'\\r'|\r: |No such file or directory" $r.StdErr 'CRLF should break the script'
}

Test 'Find-PosixAssumptions checks tracked names inside excluded folders (review regression)' {
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue
    if (-not $git) { Skip-Test 'needs git' }
    $d = New-TestDir 'excl'
    $null = & git -C $d init -q
    $blob = ('x' | & git -C $d hash-object -w --stdin)
    & git -C $d -c core.protectNTFS=false update-index --add --cacheinfo "100644,$blob,build/aux.js"
    $f = @(& $scanner -Path $d -Json | ConvertFrom-Json | ForEach-Object { $_ })
    Assert-True (@($f | Where-Object { $_.Rule -eq 'name-reserved' -and $_.File -eq 'build/aux.js' }).Count -eq 1) 'build/aux.js must be reported'
}

Test 'GitHub Action wrapper writes annotations, outputs, summary and honours fail-on' {
    $wrapper = Join-Path (Join-Path $script:RepoRoot 'tools') 'Invoke-CompatScanAction.ps1'
    $d = New-TestDir 'action'
    $out = Join-Path $d 'output.txt'
    $sum = Join-Path $d 'summary.md'
    $envs = @{ GITHUB_OUTPUT = $out; GITHUB_STEP_SUMMARY = $sum; GITHUB_WORKSPACE = $script:RepoRoot }
    $args1 = @('-NoProfile', '-NonInteractive', '-File', $wrapper, '-Path', 'tests/fixtures/posix-repo', '-FailOn', 'none')
    if (Test-OnWindows) { $args1 = @('-ExecutionPolicy', 'Bypass') + $args1 }
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList $args1 -WorkingDirectory $script:RepoRoot -Environment $envs
    Assert-Equal 0 $r.ExitCode $r.StdErr
    Assert-Match '::error file=tests/fixtures/posix-repo/package.json,line=6,title=windows-compat%3A npm-rm::' $r.StdOut
    Assert-Match '::warning file=tests/fixtures/posix-repo/src/paths.mjs,line=5,' $r.StdOut
    Assert-Match '::notice file=tests/fixtures/posix-repo/Makefile,' $r.StdOut
    $o = [IO.File]::ReadAllText($out)
    Assert-Match '(?m)^errors=\d+$' $o
    Assert-NotMatch '(?m)^errors=0$' $o
    Assert-Match '\| error \| npm-rm \|' ([IO.File]::ReadAllText($sum))
    $args2 = $args1.Clone(); $args2[$args2.Count - 1] = 'error'
    $r2 = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList $args2 -WorkingDirectory $script:RepoRoot -Environment $envs
    Assert-Equal 1 $r2.ExitCode 'fail-on error must fail on the fixture'
    $args3 = @('-NoProfile', '-NonInteractive', '-File', $wrapper, '-Path', '.', '-FailOn', 'error', '-Exclude', 'fixtures')
    if (Test-OnWindows) { $args3 = @('-ExecutionPolicy', 'Bypass') + $args3 }
    $r3 = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList $args3 -WorkingDirectory $script:RepoRoot -Environment $envs
    Assert-Equal 0 $r3.ExitCode "this repository must scan clean: $($r3.StdOut)"
}

Test 'action.yml has a name, a short description, branding and runs the wrapper' {
    $a = [IO.File]::ReadAllText((Join-Path $script:RepoRoot 'action.yml'))
    $desc = [regex]::Match($a, '(?m)^description:\s*(.+)$').Groups[1].Value.Trim()
    Assert-True ($desc.Length -gt 20 -and $desc.Length -le 125) "description length $($desc.Length)"
    Assert-Match '(?m)^name:\s*\S' $a
    Assert-Match '(?m)^branding:' $a
    Assert-Match 'tools/Invoke-CompatScanAction\.ps1' $a
    Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $script:RepoRoot 'tools') 'Invoke-CompatScanAction.ps1')) 'wrapper exists'
}
