# Tests for skills/windows-shell/scripts. ASCII only: Windows PowerShell 5.1 reads BOM-less files as ANSI.

$shellInfo = Get-ScriptPath 'windows-shell' 'Get-ShellInfo.ps1'
$invokeNative = Get-ScriptPath 'windows-shell' 'Invoke-Native.ps1'
$encodedCmd = Get-ScriptPath 'windows-shell' 'ConvertTo-EncodedCommand.ps1'

function Get-ArgvEcho {
    # Returns @(program, args-prefix) for a program that prints its argv as JSON, or $null.
    $py = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
    if ($py) { return @($py.Source, @('-c', 'import sys, json; print(json.dumps(sys.argv[1:]))')) }
    $node = Get-Command node -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($node) { return @($node.Source, @('-e', 'console.log(JSON.stringify(process.argv.slice(1)))')) }
    return $null
}

Test 'Get-ShellInfo -Json reports this PowerShell' -WindowsOnly {
    $info = & $shellInfo -Json | ConvertFrom-Json
    Assert-Equal $PSVersionTable.PSVersion.ToString() $info.PowerShellVersion
    Assert-Equal ($PSVersionTable.PSVersion.Major -ge 7) $info.AndAndSupported
    Assert-True ($info.BareBashKind -in @('WSL launcher', 'Git Bash', 'MSYS2/Cygwin bash', 'unknown bash', 'not found')) "unexpected kind $($info.BareBashKind)"
    Assert-True (Test-Path -LiteralPath $info.PowerShell51) 'powershell.exe path should exist'
}

Test 'Get-ShellInfo text output lists keys and exits 0' -WindowsOnly {
    $out = & $shellInfo
    Assert-Equal 0 $LASTEXITCODE
    Assert-Match 'PowerShellVersion' $out
    Assert-Match 'BareBashKind' $out
}

Test 'Invoke-Native round-trips quotes, backslashes, spaces and empty args' {
    $echo = Get-ArgvEcho
    if (-not $echo) { Skip-Test 'needs python or node' }
    $tricky = @('say "hi" now', 'a\b', 'trailing\', 'two  spaces', '', 'quote at end"', '\\server\share\', 'tab	inside', '%PATH%', 'a&b|c')
    $r = & $invokeNative $echo[0] (@($echo[1]) + $tricky) -PassThru
    Assert-Equal 0 $r.ExitCode "stderr: $($r.StdErr)"
    $got = @()
    foreach ($item in (ConvertFrom-Json $r.StdOut)) { $got += $item }
    Assert-Equal $tricky.Count $got.Count 'argument count'
    for ($i = 0; $i -lt $tricky.Count; $i++) { Assert-Equal $tricky[$i] $got[$i] "argument $i" }
}

Test 'Invoke-Native quoting matches CommandLineToArgvW' -WindowsOnly {
    if (-not ('WasArgv' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WasArgv {
    [DllImport("shell32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern IntPtr CommandLineToArgvW(string lpCmdLine, out int pNumArgs);
    [DllImport("kernel32.dll")]
    static extern IntPtr LocalFree(IntPtr hMem);
    public static string[] Split(string commandLine) {
        int n;
        IntPtr p = CommandLineToArgvW(commandLine, out n);
        try {
            string[] result = new string[n];
            for (int i = 0; i < n; i++) result[i] = Marshal.PtrToStringUni(Marshal.ReadIntPtr(p, i * IntPtr.Size));
            return result;
        } finally { LocalFree(p); }
    }
}
'@
    }
    $tricky = @('plain', 'with space', 'q"uote', 'back\slash', 'end\', 'end\\', '"', '\"', '', 'a\\"b')
    $line = & $invokeNative 'cmd.exe' $tricky -ShowCommandLine
    $parsed = [WasArgv]::Split($line)
    Assert-Equal ($tricky.Count + 1) $parsed.Count 'parsed count (program + args)'
    for ($i = 0; $i -lt $tricky.Count; $i++) { Assert-Equal $tricky[$i] $parsed[$i + 1] "argument $i" }
}

Test 'Invoke-Native returns the exit code and sets LASTEXITCODE' -WindowsOnly {
    $r = & $invokeNative 'cmd.exe' @('/d', '/c', 'exit 7') -PassThru
    Assert-Equal 7 $r.ExitCode
    $null = & $invokeNative 'cmd.exe' @('/d', '/c', 'exit 3')
    Assert-Equal 3 $LASTEXITCODE
}

Test 'Invoke-Native keeps stderr out of the error stream' {
    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue
    if (-not $git) { Skip-Test 'needs git' }
    $dir = New-TestDir 'nat'
    $ErrorActionPreference = 'Stop'
    $r = & $invokeNative 'git' @('rev-parse', '--verify', 'no-such-ref') -WorkingDirectory $dir -PassThru
    Assert-True ($r.ExitCode -ne 0) 'git should fail outside a repository'
    Assert-Match 'fatal' $r.StdErr
}

Test 'Invoke-Native decodes UTF-8 output' {
    $py = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
    if (-not $py) { Skip-Test 'needs python' }
    $expected = (-join ([char[]](0x41F, 0x440, 0x438, 0x432, 0x435, 0x442))) + ' ' + [char]0x2713
    $code = "import sys; sys.stdout.buffer.write(''.join(map(chr, [0x41f, 0x440, 0x438, 0x432, 0x435, 0x442, 0x20, 0x2713])).encode('utf-8'))"
    $r = & $invokeNative $py.Source @('-c', $code) -PassThru
    Assert-Equal 0 $r.ExitCode $r.StdErr
    Assert-Equal $expected $r.StdOut
}

Test 'Invoke-Native refuses cmd metacharacters for batch files' -WindowsOnly {
    $dir = New-TestDir 'bat'
    $bat = Join-Path $dir 'echo-args.cmd'
    [IO.File]::WriteAllText($bat, "@echo off`r`necho [%*]`r`n")
    $ok = & $invokeNative $bat @('hello', 'two words') -PassThru
    Assert-Equal '[hello "two words"]' $ok.StdOut.Trim()
    Assert-Throws { & $invokeNative $bat @('a&calc') -PassThru } 'Refusing'
    Assert-Throws { & $invokeNative $bat @('%PATH%') -PassThru } 'Refusing'
}

Test 'Invoke-Native finds .cmd shims through PATHEXT (npm)' -WindowsOnly {
    $npm = Get-Command npm -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -like '*.cmd' } | Select-Object -First 1
    if (-not $npm) { Skip-Test 'needs npm.cmd' }
    $r = & $invokeNative 'npm' @('--version') -PassThru
    Assert-Equal 0 $r.ExitCode $r.StdErr
    Assert-Match '^\d+\.\d+\.\d+' $r.StdOut.Trim()
}

Test 'Invoke-Native kills a program after the timeout' {
    $exe = Get-PowerShellExe
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $r = & $invokeNative $exe @('-NoProfile', '-NonInteractive', '-Command', 'Start-Sleep -Seconds 20') -TimeoutSeconds 2 -PassThru
    $sw.Stop()
    Assert-True $r.TimedOut 'should report TimedOut'
    Assert-Equal 124 $r.ExitCode
    Assert-True ($sw.Elapsed.TotalSeconds -lt 15) "took $($sw.Elapsed.TotalSeconds) s"
}

Test 'Invoke-Native passes stdin text' {
    $exe = Get-PowerShellExe
    $r = & $invokeNative $exe @('-NoProfile', '-NonInteractive', '-Command', '$input | ForEach-Object { "got:" + $_ }') -InputText "abc`n" -PassThru
    Assert-Match 'got:abc' $r.StdOut
}

Test 'ConvertTo-EncodedCommand output runs and survives quotes and dollars' {
    $code = 'Write-Output (''a"b'' + ''$c'' + " | pipe")'
    $b64 = & $encodedCmd -Command $code -Base64Only
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-EncodedCommand', $b64)
    Assert-Equal 0 $r.ExitCode $r.StdErr
    Assert-Equal 'a"b$c | pipe' $r.StdOut.Trim()
}

Test 'ConvertTo-EncodedCommand line works when typed into cmd.exe' -WindowsOnly {
    $line = & $encodedCmd -Command 'Write-Output ("x" + [char]34 + "y")'
    Assert-Match '^powershell -NoProfile -NonInteractive -EncodedCommand [A-Za-z0-9+/=]+$' $line
    $r = Invoke-Process -FilePath $env:ComSpec -ArgumentList @() -InputText "$line`r`nexit`r`n"
    Assert-Match 'x"y' $r.StdOut
}

Test 'ConvertTo-EncodedCommand prepends the progress preference' {
    $b64 = & $encodedCmd -Command '1' -Base64Only
    $decoded = [Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($b64))
    Assert-Match '^\$ProgressPreference = ''SilentlyContinue''; 1$' $decoded
    $raw = & $encodedCmd -Command '1' -Base64Only -KeepProgress
    Assert-Equal '1' ([Text.Encoding]::Unicode.GetString([Convert]::FromBase64String($raw)))
}

Test 'PowerShell 5.1 facts the skill states still hold' -WindowsOnly {
    if ($PSVersionTable.PSVersion.Major -ne 5) { Skip-Test 'Windows PowerShell 5.1 only' }
    Assert-True ($null -eq (Get-Variable -Name IsWindows -ErrorAction SilentlyContinue)) 'IsWindows should be undefined in 5.1'
    $parseErrors = $null
    $null = [System.Management.Automation.Language.Parser]::ParseInput('echo a && echo b', [ref]$null, [ref]$parseErrors)
    Assert-Equal 'InvalidEndOfLine' $parseErrors[0].ErrorId 'parse error id for &&'
    Assert-Equal 'Invoke-WebRequest' (Get-Alias curl).Definition
    Assert-Equal 'Set-Content' (Get-Alias sc).Definition
    Assert-Equal 'Where-Object' (Get-Alias where).Definition
}

Test 'Native stderr with 2>$null throws under Stop in 5.1 (documented gotcha)' -WindowsOnly {
    if ($PSVersionTable.PSVersion.Major -ne 5) { Skip-Test 'Windows PowerShell 5.1 only' }
    $dir = New-TestDir 'err'
    $r = Invoke-Child -WorkingDirectory $dir -Code '$ErrorActionPreference = ''Stop''; try { git rev-parse --verify nope 2>$null; ''no-throw'' } catch { ''threw'' }'
    Assert-Equal 'threw' $r.StdOut.Trim()
    $r2 = Invoke-Child -WorkingDirectory $dir -Code '$ErrorActionPreference = ''Stop''; try { git rev-parse --verify nope; ''no-throw:'' + $LASTEXITCODE } catch { ''threw'' }'
    Assert-Match 'no-throw:128' $r2.StdOut
}

Test 'PowerShell 7.3+ passes embedded quotes to native programs' {
    if ($PSVersionTable.PSVersion -lt [version]'7.3') { Skip-Test 'PowerShell 7.3+ only' }
    $echo = Get-ArgvEcho
    if (-not $echo) { Skip-Test 'needs python or node' }
    $exe = $echo[0]
    $pre = $echo[1]
    $out = & $exe @pre 'say "hi" now'
    Assert-Equal 'say "hi" now' (@($out | ConvertFrom-Json)[0])
}

Test 'Windows PowerShell 5.1 drops embedded quotes (documented gotcha)' -WindowsOnly {
    if ($PSVersionTable.PSVersion.Major -ne 5) { Skip-Test 'Windows PowerShell 5.1 only' }
    $echo = Get-ArgvEcho
    if (-not $echo) { Skip-Test 'needs python or node' }
    $exe = $echo[0]
    $pre = $echo[1]
    $out = & $exe @pre 'say "hi" now'
    Assert-Equal 'say hi now' (@($out | ConvertFrom-Json)[0])
}

Test 'Invoke-Native timeout kills the whole tree behind a .cmd shim (review regression)' -WindowsOnly {
    $dir = New-TestDir 'tree'
    $bat = Join-Path $dir 'slow.cmd'
    [IO.File]::WriteAllText($bat, "@echo off`r`nping -n 30 127.0.0.1 >nul`r`n")
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $r = & $invokeNative $bat @() -TimeoutSeconds 2 -PassThru
    $sw.Stop()
    Assert-True $r.TimedOut 'should time out'
    Assert-True ($sw.Elapsed.TotalSeconds -lt 15) "returned after $($sw.Elapsed.TotalSeconds) s"
}
