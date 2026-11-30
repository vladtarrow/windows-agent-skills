# Tests for skills/windows-dev-setup. ASCII only.

$doctor = Get-ScriptPath 'windows-dev-setup' 'doctor.ps1'
$addPath = Get-ScriptPath 'windows-dev-setup' 'Add-UserPath.ps1'
$scratchKey = 'Software\windows-agent-skills-tests\Environment'

function Remove-ScratchKey {
    try { [Microsoft.Win32.Registry]::CurrentUser.DeleteSubKeyTree('Software\windows-agent-skills-tests', $false) } catch { }
}

Test 'doctor runs, prints a summary and exits 0 or 1' -WindowsOnly {
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $doctor)
    Assert-True ($r.ExitCode -in @(0, 1)) "exit code $($r.ExitCode): $($r.StdErr)"
    Assert-Match 'Summary: \d+ PASS, \d+ WARN, \d+ FAIL' $r.StdOut
    Assert-Match 'PowerShell' $r.StdOut
    Assert-Equal '' $r.StdErr.Trim() 'doctor should not write errors'
}

Test 'doctor -Json returns checks with status, name and detail' -WindowsOnly {
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $doctor, '-Json', '-Quick')
    $checks = @(ConvertFrom-Json $r.StdOut | ForEach-Object { $_ })
    Assert-True ($checks.Count -ge 10) "only $($checks.Count) checks"
    foreach ($c in $checks) {
        Assert-True ($c.Status -in @('PASS', 'WARN', 'FAIL', 'INFO')) "bad status $($c.Status)"
        Assert-True ([bool]$c.Check) 'check name'
    }
    Assert-True (@($checks | Where-Object { $_.Check -eq 'Execution policy' }).Count -eq 1) 'execution policy check'
}

Test 'doctor redacts the user name and profile path' -WindowsOnly {
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $doctor)
    $user = [Environment]::UserName
    Assert-True ($r.StdOut.IndexOf("\Users\$user\", [StringComparison]::OrdinalIgnoreCase) -lt 0) 'user name leaked into output'
    Assert-True ($r.StdOut.IndexOf($env:USERPROFILE, [StringComparison]::OrdinalIgnoreCase) -lt 0) 'profile path leaked into output'
}

Test 'doctor flags the Store python3 alias when it is first on PATH' -WindowsOnly {
    $alias = Join-Path $env:LOCALAPPDATA 'Microsoft\WindowsApps\python3.exe'
    if (-not (Test-Path -LiteralPath $alias)) { Skip-Test 'no python3 Store alias on this machine' }
    $first = Get-Command python3.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($first.Source -ne $alias) { Skip-Test 'a real python3 comes first on PATH' }
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $doctor, '-Quick')
    Assert-Match 'python3\s+is the Microsoft Store alias' $r.StdOut
    $stub = Invoke-Process -FilePath $alias -ArgumentList @('--version')
    Assert-Equal 9009 $stub.ExitCode 'the alias exits with 9009'
}

Test 'Add-UserPath appends, skips duplicates, prepends and removes (scratch registry key)' -WindowsOnly {
    Remove-ScratchKey
    $d1 = New-TestDir 'p1'
    $d2 = New-TestDir 'p2'
    $savedPath = $env:Path
    try {
        $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($scratchKey)
        $k.SetValue('Path', '%SystemRoot%\system32;C:\keep', [Microsoft.Win32.RegistryValueKind]::ExpandString)
        $k.Close()
        $null = & $addPath -Path $d1 -RegistryKey $scratchKey -NoBroadcast
        $null = & $addPath -Path ($d1 + '\') -RegistryKey $scratchKey -NoBroadcast
        $null = & $addPath -Path $d2 -Prepend -RegistryKey $scratchKey -NoBroadcast
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($scratchKey)
        $value = [string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $kind = $k.GetValueKind('Path')
        $k.Close()
        Assert-Equal "$d2;%SystemRoot%\system32;C:\keep;$d1" $value
        Assert-Equal 'ExpandString' $kind.ToString() 'value kind must stay REG_EXPAND_SZ'
        Assert-True ($env:Path -like "*$d1*") 'session PATH updated'
        $null = & $addPath -Path $d1 -Remove -RegistryKey $scratchKey -NoBroadcast
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($scratchKey)
        $value2 = [string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
        $k.Close()
        Assert-Equal "$d2;%SystemRoot%\system32;C:\keep" $value2
    } finally {
        $env:Path = $savedPath
        Remove-ScratchKey
    }
}

Test 'Add-UserPath -WhatIf changes nothing and missing folders are refused' -WindowsOnly {
    Remove-ScratchKey
    try {
        $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($scratchKey)
        $k.SetValue('Path', 'C:\keep', [Microsoft.Win32.RegistryValueKind]::ExpandString)
        $k.Close()
        $d = New-TestDir 'pw'
        $out = & $addPath -Path $d -RegistryKey $scratchKey -NoBroadcast -WhatIf
        Assert-Match 'New:' $out
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($scratchKey)
        Assert-Equal 'C:\keep' ([string]$k.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames))
        $k.Close()
        Assert-Throws { & $addPath -Path (Join-Path $d 'does-not-exist') -RegistryKey $scratchKey -NoBroadcast } 'does not exist'
    } finally { Remove-ScratchKey }
}

Test 'Store-alias and policy facts in the skill hold on this machine' -WindowsOnly {
    $policy = (Get-ExecutionPolicy -List | Where-Object { $_.Scope -eq 'LocalMachine' }).ExecutionPolicy
    Assert-True ([string]$policy -in @('Restricted', 'RemoteSigned', 'Unrestricted', 'Bypass', 'AllSigned', 'Undefined')) "unexpected policy $policy"
    $d = New-TestDir 'ep'
    $script = Join-Path $d 'x.ps1'
    Write-Utf8File $script "'ran'"
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $script)
    Assert-Equal 'ran' $r.StdOut.Trim() '-ExecutionPolicy Bypass runs the script'
    $r2 = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Restricted', '-File', $script) -Environment @{ PSExecutionPolicyPreference = $null }
    # Match the language-independent error id: the message itself is localized.
    Assert-Match 'UnauthorizedAccess|SecurityError' ($r2.StdOut + $r2.StdErr) 'Restricted blocks the script'
    Assert-NotMatch '^ran$' $r2.StdOut.Trim() 'script must not run under Restricted'
}

Test 'doctor redacts user paths that git prints with forward slashes (review regression)' -WindowsOnly {
    $home2 = New-TestDir 'home'
    Write-Utf8File (Join-Path $home2 '.gitconfig') "[core]`n`tautocrlf = true`n"
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $doctor, '-Quick') -Environment @{ HOME = $home2 }
    Assert-Match 'git core.autocrlf\s+true \(set in ~/' $r.StdOut 'origin should show as ~/...'
    $user = [Environment]::UserName
    Assert-True ($r.StdOut.IndexOf("/Users/$user/", [StringComparison]::OrdinalIgnoreCase) -lt 0) 'forward-slash user path leaked'
}

Test 'Add-UserPath switches REG_SZ to REG_EXPAND_SZ when the new entry has %VAR% (review regression)' -WindowsOnly {
    Remove-ScratchKey
    try {
        $k = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($scratchKey)
        $k.SetValue('Path', 'C:\keep', [Microsoft.Win32.RegistryValueKind]::String)
        $k.Close()
        $null = & $addPath -Path '%LOCALAPPDATA%\was-test-tool' -Force -RegistryKey $scratchKey -NoBroadcast
        $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($scratchKey)
        Assert-Equal 'ExpandString' $k.GetValueKind('Path').ToString()
        $k.Close()
    } finally { Remove-ScratchKey }
}
