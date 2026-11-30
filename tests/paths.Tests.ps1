# Tests for skills/windows-paths-files. ASCII only.

$findLock = Get-ScriptPath 'windows-paths-files' 'Find-FileLock.ps1'
$removeSafe = Get-ScriptPath 'windows-paths-files' 'Remove-PathSafe.ps1'
$testName = Get-ScriptPath 'windows-paths-files' 'Test-PathName.ps1'

function Start-LockHolder {
    # Starts a hidden PowerShell that opens $File with FileShare.None and holds it for $Seconds.
    param([string]$File, [int]$Seconds = 40)
    $marker = "$File.ready"
    $code = "`$fs = [IO.File]::Open('$File', 'Open', 'ReadWrite', 'None'); [IO.File]::WriteAllText('$marker', 'ready'); Start-Sleep -Seconds $Seconds"
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = (Get-PowerShellExe)
    $psi.Arguments = '-NoProfile -NonInteractive -EncodedCommand ' + [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $p = [Diagnostics.Process]::Start($psi)
    $deadline = (Get-Date).AddSeconds(30)
    while (-not (Test-Path -LiteralPath $marker)) {
        if ((Get-Date) -gt $deadline) { throw 'lock holder did not start' }
        Start-Sleep -Milliseconds 100
    }
    return $p
}

function Stop-LockHolder {
    param($Process)
    if ($Process -and -not $Process.HasExited) { $Process.Kill(); $Process.WaitForExit() }
}

Test 'Find-FileLock names the process holding a file' -WindowsOnly {
    $d = New-TestDir 'lock'
    $f = Join-Path $d 'held.txt'
    Write-Utf8File $f 'x'
    $holder = Start-LockHolder -File $f
    try {
        $found = @(& $findLock -Path $f -Json | ConvertFrom-Json)
        Assert-True (@($found | Where-Object { $_.ProcessId -eq $holder.Id }).Count -eq 1) "PID $($holder.Id) not reported: $($found | ConvertTo-Json -Compress)"
        $inFolder = @(& $findLock -Path $d -Json | ConvertFrom-Json)
        Assert-True (@($inFolder | Where-Object { $_.ProcessId -eq $holder.Id }).Count -eq 1) 'folder mode should report the holder'
        Assert-Throws { Remove-Item -LiteralPath $f -ErrorAction Stop } '.'
    } finally { Stop-LockHolder $holder }
}

Test 'Find-FileLock reports nothing for a free file' -WindowsOnly {
    $d = New-TestDir 'free'
    $f = Join-Path $d 'free.txt'
    Write-Utf8File $f 'x'
    $json = (& $findLock -Path $f -Json) -join ''
    Assert-Equal '[]' ($json -replace '\s', '')
    Assert-Match 'No process' (& $findLock -Path $f)
}

Test 'Remove-PathSafe deletes read-only and hidden files and nested folders' {
    $d = New-TestDir 'rm'
    $t = Join-Path $d 'tree'
    $null = New-Item -ItemType Directory -Force (Join-Path (Join-Path $t 'a') 'b')
    Write-Utf8File (Join-Path $t 'ro.txt') 'r'
    Write-Utf8File (Join-Path (Join-Path (Join-Path $t 'a') 'b') 'deep.txt') 'd'
    (Get-Item -LiteralPath (Join-Path $t 'ro.txt')).Attributes = 'ReadOnly'
    if (Test-OnWindows) { (Get-Item -LiteralPath (Join-Path (Join-Path $t 'a') 'b')).Attributes = 'Directory, Hidden' }
    $res = & $removeSafe -Path $t
    Assert-Equal 0 $LASTEXITCODE
    Assert-True (-not (Test-Path -LiteralPath $t)) 'tree should be gone'
    Assert-Equal 2 $res.Files
}

Test 'Remove-PathSafe removes a junction but not its target' -WindowsOnly {
    $d = New-TestDir 'jn'
    $target = Join-Path $d 'keep'
    $null = New-Item -ItemType Directory $target
    Write-Utf8File (Join-Path $target 'precious.txt') 'keep me'
    $tree = Join-Path $d 'tree'
    $null = New-Item -ItemType Directory $tree
    $null = New-Item -ItemType Junction -Path (Join-Path $tree 'link') -Target $target
    $res = & $removeSafe -Path $tree
    Assert-Equal 0 $LASTEXITCODE
    Assert-Equal 1 $res.Links
    Assert-True (Test-Path -LiteralPath (Join-Path $target 'precious.txt')) 'junction target must survive'
    Assert-True (-not (Test-Path -LiteralPath $tree)) 'tree should be gone'
}

Test 'Remove-PathSafe deletes trees deeper than 260 characters' -WindowsOnly {
    $d = New-TestDir 'long'
    $deep = Join-Path $d 'root'
    for ($i = 0; $i -lt 7; $i++) { $deep = Join-Path $deep ('segment' + $i + ('x' * 40)) }
    Assert-True ($deep.Length -gt 300) "path only $($deep.Length) chars"
    $null = [IO.Directory]::CreateDirectory('\\?\' + $deep)
    [IO.File]::WriteAllText('\\?\' + (Join-Path $deep 'file.txt'), 'x')
    $null = & $removeSafe -Path (Join-Path $d 'root')
    Assert-Equal 0 $LASTEXITCODE
    Assert-True (-not [IO.Directory]::Exists('\\?\' + (Join-Path $d 'root'))) 'deep tree should be gone'
}

Test 'Remove-PathSafe reports the locking process and exits 1' -WindowsOnly {
    $d = New-TestDir 'rml'
    $t = Join-Path $d 'tree'
    $null = New-Item -ItemType Directory $t
    $f = Join-Path $t 'held.txt'
    Write-Utf8File $f 'x'
    $holder = Start-LockHolder -File $f
    try {
        $warnings = $null
        $null = & $removeSafe -Path $t -Retries 1 -InitialDelayMs 50 -WarningVariable warnings -WarningAction SilentlyContinue
        Assert-Equal 1 $LASTEXITCODE
        Assert-Match "held by PID $($holder.Id)" ($warnings | ForEach-Object { "$_" })
    } finally { Stop-LockHolder $holder }
    $null = & $removeSafe -Path $t
    Assert-Equal 0 $LASTEXITCODE
    Assert-True (-not (Test-Path -LiteralPath $t)) 'tree should be gone once the lock is released'
}

Test 'Remove-PathSafe refuses the current location and drive roots' {
    $d = New-TestDir 'cwd'
    Push-Location -LiteralPath $d
    try {
        $null = & $removeSafe -Path $d -WarningAction SilentlyContinue
        Assert-Equal 1 $LASTEXITCODE
        Assert-True (Test-Path -LiteralPath $d) 'current location must not be deleted'
    } finally { Pop-Location }
    $root = [IO.Path]::GetPathRoot($d)
    $res = & $removeSafe -Path $root -WhatIf -WarningAction SilentlyContinue
    Assert-Match 'refused' $res.Note
}

Test 'Remove-PathSafe -WhatIf deletes nothing' {
    $d = New-TestDir 'wi'
    $f = Join-Path $d 'x.txt'
    Write-Utf8File $f 'x'
    $null = & $removeSafe -Path $f -WhatIf
    Assert-True (Test-Path -LiteralPath $f) 'file must survive -WhatIf'
}

Test 'Remove-PathSafe deletes a file named nul created by Git Bash' -WindowsOnly {
    $bash = Get-GitBash
    if (-not $bash) { Skip-Test 'needs Git Bash' }
    $d = New-TestDir 'nul'
    $r = Invoke-Process -FilePath $bash -ArgumentList @('-c', 'echo x > nul') -WorkingDirectory $d
    Assert-Equal 0 $r.ExitCode $r.StdErr
    $nul = Join-Path $d 'nul'
    Assert-True ([IO.File]::Exists('\\?\' + $nul)) 'Git Bash should have created a real file named nul'
    $null = & $removeSafe -Path $nul
    Assert-Equal 0 $LASTEXITCODE
    Assert-True (-not [IO.File]::Exists('\\?\' + $nul)) 'nul file should be gone'
}

Test 'Test-PathName finds reserved names, bad characters, trailing dots and case collisions' {
    $names = @('docs/aux.md', 'src/CON', 'logs/nul.txt', 'COM1.log', 'a:b.txt', 'what?.md', 'dir./x.txt', 'trail ', 'README.md', 'readme.md', 'Docs/one.md', 'docs/two.md', 'ok/fine.txt')
    $f = @(& $testName -Name $names)
    $byRule = @{}
    foreach ($x in $f) { if (-not $byRule.ContainsKey($x.Rule)) { $byRule[$x.Rule] = @() }; $byRule[$x.Rule] += $x.Path }
    Assert-Equal 'docs/aux.md,src/CON,logs/nul.txt,COM1.log' ($byRule['reserved-name'] -join ',')
    Assert-Equal 'a:b.txt,what?.md' ($byRule['invalid-char'] -join ',')
    Assert-Equal 'dir./x.txt,trail ' ($byRule['trailing-dot-or-space'] -join ',')
    # 'docs' is first seen in docs/aux.md, so the later 'Docs' spelling is the collision.
    Assert-Equal 'readme.md,Docs' ($byRule['case-collision'] -join ',')
    Assert-True (@($f | Where-Object { $_.Path -eq 'ok/fine.txt' }).Count -eq 0) 'clean name flagged'
}

Test 'Test-PathName flags long paths and honours -FailOnFinding' {
    $long = ('x' * 120) + '/' + ('y' * 120) + '.txt'
    $f = @(& $testName -Name @($long) -BaseLength 60)
    Assert-Equal 'path-too-long' $f[0].Rule
    $null = & $testName -Name @('fine.txt') -FailOnFinding
    Assert-Equal 0 $LASTEXITCODE
    $null = & $testName -Name @('aux.txt') -FailOnFinding
    Assert-Equal 1 $LASTEXITCODE
}

Test 'Test-PathName -GitRepo sees index entries that cannot exist on Windows' {
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue
    if (-not $git) { Skip-Test 'needs git' }
    $d = New-TestDir 'gitnames'
    $null = & git -C $d init -q
    $blob = ('x' | & git -C $d hash-object -w --stdin)
    foreach ($n in @('aux.c', 'src/a:b.ts', 'Makefile', 'makefile')) {
        # Git for Windows refuses such names by default (core.protectNTFS); a Linux clone would not.
        & git -C $d -c core.protectNTFS=false update-index --add --cacheinfo "100644,$blob,$n"
        Assert-Equal 0 $LASTEXITCODE "update-index $n"
    }
    $f = @(& $testName -GitRepo $d)
    $rules = ($f | ForEach-Object { "$($_.Rule):$($_.Path)" }) -join ','
    Assert-Match 'reserved-name:aux.c' $rules
    Assert-Match 'invalid-char:src/a:b.ts' $rules
    Assert-Match 'case-collision:makefile' $rules
}

Test 'Test-PathName -Path walks a folder' {
    $d = New-TestDir 'walk'
    $null = New-Item -ItemType Directory (Join-Path $d 'sub')
    Write-Utf8File (Join-Path (Join-Path $d 'sub') 'ok.txt') 'x'
    $f = @(& $testName -Path $d)
    Assert-Equal 0 $f.Count
}

Test 'Get-Item FullName expands 8.3 short names, Resolve-Path keeps them' -WindowsOnly {
    $t = $env:TEMP
    if ($t -notmatch '~\d') { Skip-Test 'TEMP has no 8.3 short name on this machine' }
    Assert-NotMatch '~\d' (Get-Item -LiteralPath $t).FullName 'Get-Item'
    Assert-Match '~\d' (Resolve-Path -LiteralPath $t).ProviderPath 'Resolve-Path'
}

Test 'symbolic links need admin or Developer Mode, junctions and hard links do not' -WindowsOnly {
    $d = New-TestDir 'links'
    Write-Utf8File (Join-Path $d 'f.txt') 'x'
    $null = New-Item -ItemType Directory (Join-Path $d 'dir')
    $null = New-Item -ItemType Junction -Path (Join-Path $d 'jn') -Target (Join-Path $d 'dir')
    $null = New-Item -ItemType HardLink -Path (Join-Path $d 'hl.txt') -Target (Join-Path $d 'f.txt')
    Assert-True (Test-Path -LiteralPath (Join-Path $d 'jn')) 'junction'
    Assert-True (Test-Path -LiteralPath (Join-Path $d 'hl.txt')) 'hard link'
    $principal = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
    $admin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    $dev = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -ErrorAction SilentlyContinue)
    $devMode = $dev -and (@($dev.PSObject.Properties | ForEach-Object { $_.Name }) -contains 'AllowDevelopmentWithoutDevLicense') -and $dev.AllowDevelopmentWithoutDevLicense -eq 1
    if ($admin -or $devMode) { Skip-Test 'running as admin or with Developer Mode: symlinks are allowed here' }
    Assert-Throws { New-Item -ItemType SymbolicLink -Path (Join-Path $d 'sl.txt') -Target (Join-Path $d 'f.txt') -ErrorAction Stop } '.'
}

Test 'git skips paths over 260 characters unless core.longpaths is true (documented gotcha)' -WindowsOnly {
    $d = New-TestDir 'glong'
    $null = & git -C $d init -q
    $deep = $d
    for ($i = 0; $i -lt 6; $i++) { $deep = Join-Path $deep ('dir' + $i + ('z' * 45)) }
    $null = [IO.Directory]::CreateDirectory('\\?\' + $deep)
    [IO.File]::WriteAllText('\\?\' + (Join-Path $deep 'deep-file.txt'), 'x')
    $r = Invoke-Process -FilePath 'git' -ArgumentList @('-c', 'core.longpaths=false', 'add', '-A') -WorkingDirectory $d
    Assert-Equal 0 $r.ExitCode 'git add exits 0 even though it skipped the file'
    Assert-Match 'Filename too long' $r.StdErr
    $listed = Invoke-Process -FilePath 'git' -ArgumentList @('ls-files') -WorkingDirectory $d
    Assert-Equal '' $listed.StdOut.Trim() 'nothing staged without core.longpaths'
    $r2 = Invoke-Process -FilePath 'git' -ArgumentList @('-c', 'core.longpaths=true', 'add', '-A') -WorkingDirectory $d
    Assert-Equal 0 $r2.ExitCode $r2.StdErr
    $listed2 = Invoke-Process -FilePath 'git' -ArgumentList @('-c', 'core.longpaths=true', 'ls-files') -WorkingDirectory $d
    Assert-Match 'deep-file.txt' $listed2.StdOut
    $null = & $removeSafe -Path $d
}

Test 'Remove-PathSafe refuses system folders, their parents and 8.3 aliases (review regression)' {
    $d = New-TestDir 'prot'
    Push-Location -LiteralPath $d
    try {
        $targets = New-Object System.Collections.Generic.List[string]
        if (Test-OnWindows) {
            foreach ($t in @((Join-Path $env:SystemRoot 'System32'), $env:ProgramData, (Split-Path -Parent $env:USERPROFILE), (Join-Path $env:USERPROFILE '..'), $env:LOCALAPPDATA)) { if ($t) { $targets.Add($t) } }
            try { $short = (New-Object -ComObject Scripting.FileSystemObject).GetFolder($env:ProgramFiles).ShortPath; if ($short -and $short -ne $env:ProgramFiles) { $targets.Add($short) } } catch { }
        } else {
            $targets.Add('/usr'); $targets.Add('/etc/ssl'); $targets.Add((Split-Path -Parent $HOME))
        }
        foreach ($t in $targets) {
            $res = & $removeSafe -Path $t -WhatIf -WarningAction SilentlyContinue
            Assert-Match 'refused' $res.Note "must refuse $t"
        }
    } finally { Pop-Location }
}

Test 'Test-PathName accepts backslash paths in -Name (review regression)' {
    $f = @(& $testName -Name 'docs\aux.md')
    Assert-Equal 'reserved-name' (($f | ForEach-Object { $_.Rule }) -join ',')
}
