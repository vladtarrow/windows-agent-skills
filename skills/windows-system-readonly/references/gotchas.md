# windows-system-readonly gotchas

**Measured** entries were checked on Windows 10 22H2 Home without admin, in Windows PowerShell 5.1.19041. **Documented** entries come from Microsoft documentation.

## Access without admin

| Works without admin (Measured) | Needs admin or fails |
|---|---|
| `Get-Service`, `Get-CimInstance Win32_Service`, `sc.exe qc` | details of some protected services |
| `Get-ScheduledTask`, `Get-ScheduledTaskInfo`, `schtasks /query` | tasks owned by other users may be hidden |
| `Get-WinEvent` on System and Application | Security log: `Get-WinEvent -LogName Security` fails with `LogInfoUnavailable` (Measured) |
| `Get-NetTCPConnection`, `Get-NetUDPEndpoint` | |
| `Get-CimInstance Win32_Process` (all processes, CPU times, working set) | `CommandLine` and `ExecutablePath` of other users' and system processes are empty |
| `Get-NetFirewallProfile`, `Get-MpComputerStatus`, `Get-HotFix` | changing any of them |
| registry reads under `HKLM:\SOFTWARE` and `HKLM:\SYSTEM\CurrentControlSet\Control` | `fsutil` queries such as `fsutil volume diskfree` (`Access is denied`, Measured) |

`Get-Process` properties such as `.CPU`, `.Path` and `.StartTime` throw or return nothing for processes you cannot open, and under `Set-StrictMode` the error becomes terminating. Measured: sorting all processes by `.CPU` took about 9 s, against about 1 s for the `KernelModeTime`/`UserModeTime` columns of `Win32_Process`.

## Things that look read-only but are not

- `Get-WmiObject Win32_Product` / `Get-CimInstance Win32_Product` makes Windows Installer check, and sometimes reconfigure, every MSI package (Documented: Microsoft support article "Event log message indicates that the Windows Installer reconfigured all installed applications"). Read the Uninstall registry keys instead.
- `winget list` may ask to accept source agreements on first use. Accepting them is the user's choice.
- `schtasks /run`, `sc.exe start` and `Get-ScheduledTask | Start-ScheduledTask` are actions, not queries.
- `wevtutil cl` and `Clear-EventLog` erase evidence. Never run them to "clean up".

## Event logs

- `Get-WinEvent` with no matches throws `No events were found that match the specified selection criteria` (`NoMatchingEventsFound`). Use `-ErrorAction SilentlyContinue`, or catch on the error ID.
- Use `-FilterHashtable`, which filters server-side and is fast. Piping all events into `Where-Object` can take minutes.
- `Get-EventLog` exists only in Windows PowerShell 5.1.
- Event messages are localized. Match on `ProviderName` and `Id`, never on message text.

Common event IDs (Documented):

| Log | Source | Id | Meaning |
|---|---|---|---|
| System | Microsoft-Windows-Kernel-Power | 41 | rebooted without a clean shutdown (power loss, hard hang, crash) |
| System | EventLog | 6008 | the previous shutdown was unexpected |
| System | EventLog | 6005 / 6006 | event log started / stopped (boot and shutdown markers) |
| System | User32 | 1074 | a process or user started a restart or shutdown (the message says who) |
| System | Microsoft-Windows-WER-SystemErrorReporting | 1001 | bugcheck (blue screen) after the restart |
| System | Service Control Manager | 7000, 7001, 7009, 7011, 7023, 7024, 7031, 7034 | service failed to start, timed out, or terminated unexpectedly |
| System | disk / storport / Ntfs | 7, 129, 153, 55 | bad block, reset, retried I/O, file system corruption |
| System | DistributedCOM | 10016 | permission noise; usually harmless |
| Application | Application Error | 1000 | a program crashed (the message names the faulting module) |
| Application | Application Hang | 1002 | a program stopped responding |
| Application | .NET Runtime | 1026 | unhandled .NET exception |
| Application | Windows Error Reporting | 1001 | crash report summary |

## Services

- "Automatic (Trigger Start)" and "Automatic (Delayed Start)" services are often stopped by design. On the test machine 7 automatic services were stopped, for example `edgeupdate`, `gpsvc` and `sppsvc` (Measured), and all of them were normal.
- `Win32_Service.ExitCode` 0 together with a stopped state usually means the service ended normally. 1077 means it has never been started since boot.
- Display names are localized. Query by `Name`, the short service name.

## Scheduled tasks

- `LastTaskResult`: 0 success, `0x41301` (267009) running, `0x41303` (267011) never run, `0x41306` (267014) terminated by the user, `0x800710E0` the operator or administrator refused the request (often the "start only on AC power" condition).
- Per-user tasks such as `OneDrive Standalone Update Task-S-1-5-21-...` include the user's SID in their name. Treat it as personal data when you share output.
- `Get-ScheduledTaskInfo` costs one RPC call per task. Filter by `TaskPath` first (for example, skip `\Microsoft\`).

## Pending reboot

Read-only checks (Documented):
- `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending` exists.
- `HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired` exists.
- `HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager` has a `PendingFileRenameOperations` value. Installers set it, and it may be stale.

## Output that changes with the language

- `netstat`, `schtasks`, `sc.exe` and `systeminfo` print localized labels. Measured: `fsutil` errors came out in Russian, as cp866 mojibake. Parse only stable columns, or use the PowerShell cmdlets, which return objects.
- `netstat -ano` state names can be localized. To detect a TCP listener, check that the foreign address is `0.0.0.0:0` or `[::]:0` (that is what `Get-PortOwner.ps1` does when the NetTCPIP cmdlets are missing).
