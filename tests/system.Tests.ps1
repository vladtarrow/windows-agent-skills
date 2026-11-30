# Tests for skills/windows-system-readonly. ASCII only.

$snapshot = Get-ScriptPath 'windows-system-readonly' 'Get-SystemSnapshot.ps1'
$portOwner = Get-ScriptPath 'windows-system-readonly' 'Get-PortOwner.ps1'
$events = Get-ScriptPath 'windows-system-readonly' 'Get-RecentEvents.ps1'
$software = Get-ScriptPath 'windows-system-readonly' 'Get-InstalledSoftware.ps1'

Test 'Get-SystemSnapshot -Json has every section without errors' -WindowsOnly {
    $j = & $snapshot -Json | ConvertFrom-Json
    foreach ($s in @('os', 'cpu', 'memory', 'disks', 'processes', 'ports', 'services', 'tasks', 'events', 'reboot')) {
        Assert-True (@($j.PSObject.Properties | ForEach-Object { $_.Name }) -contains $s) "missing section $s"
        $v = $j.$s
        if ($v -and -not ($v -is [array]) -and (@($v.PSObject.Properties | ForEach-Object { $_.Name }) -contains 'Error')) {
            throw "section $s failed: $($v.Error)"
        }
    }
    Assert-True ($j.memory.TotalGB -gt 0) 'memory total'
    Assert-True ($j.processes.Count -gt 10) 'process count'
}

Test 'Get-SystemSnapshot accepts a comma-separated -Section through powershell -File' -WindowsOnly {
    $r = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $snapshot, '-Section', 'os,disks', '-Json')
    Assert-Equal 0 $r.ExitCode $r.StdErr
    $j = $r.StdOut | ConvertFrom-Json
    Assert-Equal 'os,disks' ((@($j.PSObject.Properties | ForEach-Object { $_.Name })) -join ',')
}

Test 'Get-SystemSnapshot text output has section headers' -WindowsOnly {
    $out = & $snapshot -Section os, memory, reboot
    Assert-Match '== os' $out
    Assert-Match '== reboot' $out
}

Test 'Get-PortOwner finds the process listening on a port we open' -WindowsOnly {
    $listener = New-Object System.Net.Sockets.TcpListener ([System.Net.IPAddress]::Loopback, 0)
    $listener.Start()
    try {
        $port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
        $rows = @(& $portOwner -Port $port -Json | ConvertFrom-Json)
        Assert-True (@($rows | Where-Object { $_.ProcessId -eq $PID }).Count -ge 1) "PID $PID not found for port ${port}: $($rows | ConvertTo-Json -Compress)"
        $viaFile = Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $portOwner, '-Port', "1,$port", '-Json')
        Assert-Match "`"ProcessId`":\s+$PID" $viaFile.StdOut 'comma-separated ports via -File'
    } finally { $listener.Stop() }
}

Test 'Get-PortOwner reports a free port as free' -WindowsOnly {
    $out = & $portOwner -Port 1
    Assert-Match 'Nothing is using TCP port' $out
    Assert-Equal '[]' ((& $portOwner -Port 1 -Json) -join '').Trim()
}

Test 'Get-RecentEvents returns events or an empty result, never an error' -WindowsOnly {
    $j = & $events -Hours 168 -Level Critical, Error, Warning -Max 5 -Json | ConvertFrom-Json
    Assert-True ($null -ne $j) 'json'
    $none = & $events -Id 65000 -Hours 1
    Assert-Match 'No matching events' $none
    $sec = & $events -LogName Security -Hours 1 -Json -WarningAction SilentlyContinue | ConvertFrom-Json
    Assert-True ($null -ne $sec) 'security query returns json even without admin'
}

Test 'Get-InstalledSoftware lists registry programs and filters by name' -WindowsOnly {
    $all = @(& $software -Json | ConvertFrom-Json)
    Assert-True ($all.Count -gt 0) 'some software should be installed'
    $first = $all[0].Name
    $word = ($first -split '\s+')[0]
    $filtered = @(& $software -Name $word -Json | ConvertFrom-Json)
    Assert-True ($filtered.Count -ge 1) "filter '$word' found nothing"
    Assert-Match 'No installed program' (& $software -Name 'zz-no-such-program-zz')
}

Test 'Get-InstalledSoftware never queries Win32_Product' {
    $text = [IO.File]::ReadAllText($software)
    $code = ($text -split "`n" | Where-Object { $_ -notmatch '^\s*#' -and $_ -notmatch 'Never use Win32_Product' -and $_ -notmatch 'Win32_Product \(Get-WmiObject' }) -join "`n"
    Assert-NotMatch 'Get-(Wmi|Cim)\w*\s+Win32_Product' $code
}
