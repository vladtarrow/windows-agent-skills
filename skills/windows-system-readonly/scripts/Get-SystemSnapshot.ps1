<#
.SYNOPSIS
One read-only snapshot of a Windows machine: OS and uptime, CPU, memory, disks, top processes,
listening ports, stopped automatic services, failing scheduled tasks, recent errors, pending reboot.

.DESCRIPTION
Works without admin. Sections that need more rights say so instead of failing. Changes nothing.
Scheduled tasks under \Microsoft\ are skipped unless -AllTasks, which is slower.

.EXAMPLE
& .\Get-SystemSnapshot.ps1

.EXAMPLE
& .\Get-SystemSnapshot.ps1 -Section disks, events -Hours 48

.EXAMPLE
& .\Get-SystemSnapshot.ps1 -Json | Out-File snapshot.json -Encoding UTF8
#>
[CmdletBinding()]
param(
    # Any of: os, cpu, memory, disks, processes, ports, services, tasks, events, reboot.
    [string[]]$Section = @('os', 'cpu', 'memory', 'disks', 'processes', 'ports', 'services', 'tasks', 'events', 'reboot'),
    # Look back this many hours for event log errors and task failures.
    [int]$Hours = 24,
    [int]$Top = 5,
    [switch]$AllTasks,
    [switch]$Json
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Get-SystemSnapshot inspects Windows; this is not Windows.'
    exit 2
}

# powershell -File passes "-Section os,disks" as the single string 'os,disks'; accept both forms.
$known = @('os', 'cpu', 'memory', 'disks', 'processes', 'ports', 'services', 'tasks', 'events', 'reboot')
$Section = @($Section | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim().ToLowerInvariant() } | Where-Object { $_ })
foreach ($s in $Section) { if ($known -notcontains $s) { throw "Unknown section '$s'. Use: $($known -join ', ')" } }

$snapshot = [ordered]@{}
function Invoke-Section {
    param([string]$Name, [scriptblock]$Body)
    if ($Section -notcontains $Name) { return }
    try { $snapshot[$Name] = & $Body } catch { $snapshot[$Name] = [pscustomobject]@{ Error = $_.Exception.Message } }
}

Invoke-Section 'os' {
    $os = Get-CimInstance Win32_OperatingSystem
    $uptime = (Get-Date) - $os.LastBootUpTime
    [pscustomobject]@{
        Caption = $os.Caption; Version = $os.Version; Build = $os.BuildNumber; Architecture = $os.OSArchitecture
        LastBoot = $os.LastBootUpTime.ToString('s'); UptimeHours = [math]::Round($uptime.TotalHours, 1)
    }
}

Invoke-Section 'cpu' {
    $cpus = @(Get-CimInstance Win32_Processor)
    [pscustomobject]@{
        Name = ($cpus | Select-Object -First 1).Name.Trim()
        Cores = ($cpus | Measure-Object NumberOfCores -Sum).Sum
        LogicalProcessors = ($cpus | Measure-Object NumberOfLogicalProcessors -Sum).Sum
        LoadPercent = [math]::Round(($cpus | Measure-Object LoadPercentage -Average).Average, 0)
    }
}

Invoke-Section 'memory' {
    $os = Get-CimInstance Win32_OperatingSystem
    $total = [double]$os.TotalVisibleMemorySize * 1KB
    $free = [double]$os.FreePhysicalMemory * 1KB
    [pscustomobject]@{ TotalGB = [math]::Round($total / 1GB, 1); FreeGB = [math]::Round($free / 1GB, 1); UsedPercent = [math]::Round(100 * ($total - $free) / $total, 0) }
}

Invoke-Section 'disks' {
    @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
        $pct = $null
        if ($_.Size) { $pct = [math]::Round(100 * $_.FreeSpace / $_.Size, 0) }
        [pscustomobject]@{ Drive = $_.DeviceID; Label = $_.VolumeName; SizeGB = [math]::Round($_.Size / 1GB, 1); FreeGB = [math]::Round($_.FreeSpace / 1GB, 1); FreePercent = $pct }
    })
}

Invoke-Section 'processes' {
    # Win32_Process gives CPU times for every process without opening handles (Get-Process .CPU is
    # access-denied for many system processes and slow to fail).
    $procs = @(Get-CimInstance Win32_Process | ForEach-Object {
        [pscustomobject]@{ Id = [int]$_.ProcessId; Name = $_.Name; CpuSeconds = [math]::Round(([double]$_.KernelModeTime + [double]$_.UserModeTime) / 1e7, 0); WorkingSetMB = [math]::Round([double]$_.WorkingSetSize / 1MB, 0) }
    })
    [pscustomobject]@{
        Count = $procs.Count
        TopCpuSeconds = @($procs | Where-Object { $_.Id -ne 0 } | Sort-Object CpuSeconds -Descending | Select-Object -First $Top | Select-Object Id, Name, CpuSeconds)
        TopMemoryMB = @($procs | Sort-Object WorkingSetMB -Descending | Select-Object -First $Top | Select-Object Id, Name, WorkingSetMB)
    }
}

Invoke-Section 'ports' {
    $names = @{}
    foreach ($p in (Get-Process)) { $names[$p.Id] = $p.ProcessName }
    @(Get-NetTCPConnection -State Listen -ErrorAction Stop |
        Sort-Object LocalPort -Unique |
        ForEach-Object {
            $n = $names[[int]$_.OwningProcess]
            [pscustomobject]@{ Port = $_.LocalPort; Address = $_.LocalAddress; ProcessId = $_.OwningProcess; Process = $n }
        })
}

Invoke-Section 'services' {
    @(Get-CimInstance Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" |
        Sort-Object Name |
        ForEach-Object { [pscustomobject]@{ Name = $_.Name; DisplayName = $_.DisplayName; State = $_.State; ExitCode = $_.ExitCode } })
}

Invoke-Section 'tasks' {
    $since = (Get-Date).AddHours(-$Hours)
    # 0 = success, 0x41301 = running, 0x41303 = has not run yet, 0x41306 = terminated by user.
    $ok = @(0, 267009, 267011, 267014)
    $tasks = @(Get-ScheduledTask | Where-Object { $_.State -ne 'Disabled' })
    if (-not $AllTasks) { $tasks = @($tasks | Where-Object { $_.TaskPath -notlike '\Microsoft\*' }) }
    @($tasks | ForEach-Object {
        $info = $null
        try { $info = $_ | Get-ScheduledTaskInfo -ErrorAction Stop } catch { }
        if ($info -and $info.LastRunTime -and $info.LastRunTime -gt $since -and ($ok -notcontains [int64]$info.LastTaskResult)) {
            [pscustomobject]@{ Task = $_.TaskPath + $_.TaskName; LastRun = $info.LastRunTime.ToString('s'); LastResult = ('0x{0:X8}' -f [int64]$info.LastTaskResult) }
        }
    })
}

Invoke-Section 'events' {
    $since = (Get-Date).AddHours(-$Hours)
    $all = @()
    foreach ($log in @('System', 'Application')) {
        # Get-WinEvent throws when nothing matches; that is not an error here.
        $all += @(Get-WinEvent -FilterHashtable @{ LogName = $log; Level = 1, 2; StartTime = $since } -MaxEvents 500 -ErrorAction SilentlyContinue)
    }
    @($all | Group-Object { "$($_.LogName)|$($_.ProviderName)|$($_.Id)" } | Sort-Object Count -Descending | Select-Object -First ($Top * 2) | ForEach-Object {
        $latest = $_.Group | Sort-Object TimeCreated -Descending | Select-Object -First 1
        $msg = ''
        if ($latest.Message) { $msg = ($latest.Message -split "`r?`n")[0] }
        if ($msg.Length -gt 160) { $msg = $msg.Substring(0, 160) + '...' }
        [pscustomobject]@{ Log = $latest.LogName; Source = $latest.ProviderName; Id = $latest.Id; Count = $_.Count; Latest = $latest.TimeCreated.ToString('s'); Message = $msg }
    })
}

Invoke-Section 'reboot' {
    $reasons = @()
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending') { $reasons += 'Component Based Servicing' }
    if (Test-Path 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired') { $reasons += 'Windows Update' }
    $pfro = Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager' -Name PendingFileRenameOperations -ErrorAction SilentlyContinue
    if ($pfro) { $reasons += 'pending file renames' }
    [pscustomobject]@{ Pending = ($reasons.Count -gt 0); Reasons = ($reasons -join ', ') }
}

if ($Json) {
    ConvertTo-Json -InputObject ([pscustomobject]$snapshot) -Depth 5
    exit 0
}

foreach ($k in $snapshot.Keys) {
    Write-Output "== $k"
    $v = $snapshot[$k]
    if ($null -eq $v -or (($v -is [array]) -and $v.Count -eq 0)) { Write-Output '  (none)'; continue }
    if ($k -eq 'processes' -and -not ($v.PSObject.Properties.Name -contains 'Error')) {
        Write-Output "  $($v.Count) processes"
        Write-Output '  top CPU seconds:'
        $v.TopCpuSeconds | Format-Table -AutoSize | Out-String -Width 200 | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ } | ForEach-Object { "    $_" }
        Write-Output '  top memory MB:'
        $v.TopMemoryMB | Format-Table -AutoSize | Out-String -Width 200 | ForEach-Object { $_.TrimEnd() } | Where-Object { $_ } | ForEach-Object { "    $_" }
        continue
    }
    $v | Format-Table -AutoSize -Wrap | Out-String -Width 200 | ForEach-Object { $_ -split "`r?`n" } | Where-Object { $_.Trim() } | ForEach-Object { "  $_" }
}
exit 0
