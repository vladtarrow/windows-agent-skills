---
name: windows-system-readonly
description: "Use when asked what is happening on a Windows machine and the answer must come from read-only inspection: which process holds port 3000 (EADDRINUSE), why a service is stopped, what failed in the event log, which scheduled task failed, why the PC rebooted, what is installed, disk, memory and CPU state. Non-admin PowerShell recipes for services, scheduled tasks, event logs, processes, ports, installed software, disks and pending reboots, plus a snapshot script. Read-only by default: stopping, restarting, disabling, deleting or changing anything needs the user's explicit approval."
license: MIT
---

# Inspect Windows, read-only

## The contract

1. **Read first, change nothing.** Everything in this skill only reads. That covers `Get-*` cmdlets, `sc.exe query`/`qc`, `schtasks /query`, `netstat -ano`, `tasklist` and `wevtutil qe`.
2. **Every change needs an explicit yes from the user, every time.** Say what will change, how to undo it, and what could break. Changes include `Stop-`/`Start-`/`Restart-`/`Set-Service`, `sc.exe config`, `Stop-Process`/`taskkill`, `schtasks /change|/delete|/run`, `Register-`/`Unregister-`/`Disable-ScheduledTask`, clearing logs, registry writes, `netsh` and firewall rules, Defender settings and exclusions, `bcdedit`, `sfc`, `DISM`, `chkdsk /f`, `powercfg` changes, and uninstalling software.
3. **You are probably not admin.** The Security log, some service details and other users' command lines are unavailable without admin. Report "needs admin" and let the user decide. Never request elevation yourself.
4. **Never query `Win32_Product`** (`Get-WmiObject`/`Get-CimInstance Win32_Product`). Enumerating it makes Windows Installer verify every MSI package. That is slow and can trigger repairs, so it is not read-only. Use `scripts/Get-InstalledSoftware.ps1`.
5. **`sc` in PowerShell is `Set-Content`.** Always type `sc.exe`.

## Start here

```powershell
& <this-skill>/scripts/Get-SystemSnapshot.ps1            # or -Json, or -Section disks,events -Hours 48
```

It covers OS and uptime, CPU, memory, disks, the top processes by CPU time and memory, listening ports with their owners, stopped automatic services, failing non-Microsoft scheduled tasks, grouped errors from the System and Application logs, and pending-reboot flags.

## Recipes (all run without admin; the test suite executes every one)

Services:

```powershell
Get-Service | Where-Object Status -eq 'Running' | Select-Object -First 5 Name, DisplayName
Get-CimInstance Win32_Service -Filter "StartMode='Auto' AND State<>'Running'" | Select-Object Name, State, ExitCode
sc.exe qc Winmgmt
```

Many "Automatic (Trigger Start)" or "Delayed" services are stopped by design. A stopped service is a problem only when its exit code is non-zero or the System log has Service Control Manager errors (7000–7034) for it.

Scheduled tasks:

```powershell
Get-ScheduledTask | Where-Object State -ne 'Disabled' | Select-Object -First 5 TaskPath, TaskName, State
Get-ScheduledTask | Where-Object TaskPath -notlike '\Microsoft\*' | Get-ScheduledTaskInfo | Select-Object TaskName, LastRunTime, LastTaskResult, NextRunTime
(schtasks /query /fo csv /nh | Measure-Object).Count
```

`LastTaskResult` 0 means success, 267009 (0x41301) running, 267011 (0x41303) never run, and 267014 (0x41306) terminated by the user. Other values are failures; show them in hex.

Event logs:

```powershell
Get-WinEvent -FilterHashtable @{ LogName = 'System'; Level = 1, 2; StartTime = (Get-Date).AddDays(-1) } -MaxEvents 10 -ErrorAction SilentlyContinue | Select-Object TimeCreated, Id, ProviderName, LevelDisplayName
Get-WinEvent -ListLog Application, System | Select-Object LogName, RecordCount, LastWriteTime
```

`Get-WinEvent` throws `No events were found that match the specified selection criteria` when nothing matches, so catch it or use `-ErrorAction SilentlyContinue`. `Get-EventLog` does not exist in PowerShell 7. Levels are 1 Critical, 2 Error, 3 Warning, 4 Information. Common event IDs are listed in [references/gotchas.md](references/gotchas.md). `scripts/Get-RecentEvents.ps1` wraps all of this.

Processes and ports:

```powershell
Get-CimInstance Win32_Process | Sort-Object WorkingSetSize -Descending | Select-Object -First 5 ProcessId, Name, @{ n = 'MB'; e = { [math]::Round($_.WorkingSetSize / 1MB) } }
Get-CimInstance Win32_Process -Filter "Name = 'powershell.exe'" | Select-Object ProcessId, ParentProcessId, CommandLine
Get-NetTCPConnection -State Listen | Sort-Object LocalPort | Select-Object -First 10 LocalAddress, LocalPort, OwningProcess
```

To find who holds a port, run `scripts/Get-PortOwner.ps1 -Port 3000`. PID 4 is the kernel (`System`). For ports 80 and 443 that usually means `http.sys` (IIS, WinRM or another HTTP service), not a normal process.

Disks, OS, updates and startup:

```powershell
Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | Select-Object DeviceID, @{ n = 'FreeGB'; e = { [math]::Round($_.FreeSpace / 1GB, 1) } }, @{ n = 'SizeGB'; e = { [math]::Round($_.Size / 1GB, 1) } }
Get-CimInstance Win32_OperatingSystem | Select-Object Caption, Version, BuildNumber, LastBootUpTime
Get-HotFix | Sort-Object InstalledOn -Descending | Select-Object -First 5 HotFixID, InstalledOn
Get-CimInstance Win32_StartupCommand | Select-Object Name, Command, Location
```

Network and security status (local reads, no network traffic):

```powershell
Get-NetIPConfiguration | Select-Object InterfaceAlias, IPv4Address, IPv4DefaultGateway
Get-NetFirewallProfile | Select-Object Name, Enabled
```

`Get-MpComputerStatus` shows Defender status without admin. Changing Defender, firewall or network settings is always the user's call.

## Scripts

All are read-only and run on Windows PowerShell 5.1 and PowerShell 7 without admin.

- `scripts/Get-SystemSnapshot.ps1 [-Section ...] [-Hours 24] [-Top 5] [-AllTasks] [-Json]`
- `scripts/Get-PortOwner.ps1 -Port 3000[,8080] [-Protocol TCP|UDP] [-All] [-Json]`: PID, name, path and command line.
- `scripts/Get-RecentEvents.ps1 [-LogName System,Application] [-Level Critical,Error] [-Hours 24] [-Id 41,6008] [-ProviderName X] [-Max 50] [-Json]`
- `scripts/Get-InstalledSoftware.ps1 [-Name python] [-IncludeStore] [-Json]`: registry-based. It never touches `Win32_Product`.

## More

[references/gotchas.md](references/gotchas.md) covers event ID meanings, pending-reboot keys, trigger-start services, access limits and localized output.
