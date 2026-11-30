<#
.SYNOPSIS
Shows which processes hold a file (or the files in a folder) open, so it cannot be deleted or renamed. Read-only.

.DESCRIPTION
Uses the Windows Restart Manager API (rstrtmgr.dll), the same mechanism installers use to ask
"close these programs first". It needs no admin rights and works for processes of the current user;
processes of other users or services show up with less detail.

For a folder, every file under it (up to -MaxFiles) is checked, and processes whose executable lives
inside the folder are added. A folder can also be blocked by a process whose current directory is inside
it; Windows does not expose that, so check open terminals and editors too.

Never stops anything. Ask the user before you stop a process you did not start.

.EXAMPLE
& .\Find-FileLock.ps1 -Path .\node_modules\esbuild\esbuild.exe

.EXAMPLE
& .\Find-FileLock.ps1 -Path .\.venv -Json
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)][string[]]$Path,
    [int]$MaxFiles = 5000,
    [switch]$Json
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Find-FileLock uses the Windows Restart Manager; this is not Windows.'
    exit 2
}

if (-not ('WasRestartManager' -as [type])) {
    Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;
using System.Text;

public static class WasRestartManager {
    [StructLayout(LayoutKind.Sequential)]
    struct RM_UNIQUE_PROCESS {
        public int dwProcessId;
        public System.Runtime.InteropServices.ComTypes.FILETIME ProcessStartTime;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    struct RM_PROCESS_INFO {
        public RM_UNIQUE_PROCESS Process;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 256)] public string strAppName;
        [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 64)] public string strServiceShortName;
        public int ApplicationType;
        public uint AppStatus;
        public uint TSSessionId;
        [MarshalAs(UnmanagedType.Bool)] public bool bRestartable;
    }

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmStartSession(out uint pSessionHandle, int dwSessionFlags, StringBuilder strSessionKey);

    [DllImport("rstrtmgr.dll")]
    static extern int RmEndSession(uint pSessionHandle);

    [DllImport("rstrtmgr.dll", CharSet = CharSet.Unicode)]
    static extern int RmRegisterResources(uint pSessionHandle, uint nFiles, string[] rgsFilenames,
        uint nApplications, RM_UNIQUE_PROCESS[] rgApplications, uint nServices, string[] rgsServiceNames);

    [DllImport("rstrtmgr.dll")]
    static extern int RmGetList(uint dwSessionHandle, out uint pnProcInfoNeeded, ref uint pnProcInfo,
        [In, Out] RM_PROCESS_INFO[] rgAffectedApps, ref uint lpdwRebootReasons);

    public class Locker {
        public int ProcessId;
        public string AppName;
        public string ServiceName;
        public int ApplicationType;
    }

    public static List<Locker> GetLockers(string[] files) {
        uint handle;
        StringBuilder key = new StringBuilder(64);
        int rc = RmStartSession(out handle, 0, key);
        if (rc != 0) throw new InvalidOperationException("RmStartSession failed with code " + rc);
        List<Locker> result = new List<Locker>();
        try {
            rc = RmRegisterResources(handle, (uint)files.Length, files, 0, null, 0, null);
            if (rc != 0) throw new InvalidOperationException("RmRegisterResources failed with code " + rc);
            uint needed = 0, count = 0, reasons = 0;
            rc = RmGetList(handle, out needed, ref count, null, ref reasons);
            if (rc == 234) {
                RM_PROCESS_INFO[] infos = new RM_PROCESS_INFO[needed];
                count = needed;
                rc = RmGetList(handle, out needed, ref count, infos, ref reasons);
                if (rc != 0) throw new InvalidOperationException("RmGetList failed with code " + rc);
                for (int i = 0; i < count; i++) {
                    Locker l = new Locker();
                    l.ProcessId = infos[i].Process.dwProcessId;
                    l.AppName = infos[i].strAppName;
                    l.ServiceName = infos[i].strServiceShortName;
                    l.ApplicationType = infos[i].ApplicationType;
                    result.Add(l);
                }
            } else if (rc != 0) {
                throw new InvalidOperationException("RmGetList failed with code " + rc);
            }
        } finally {
            RmEndSession(handle);
        }
        return result;
    }
}
'@
}

$appTypes = @{ 0 = 'unknown'; 1 = 'window'; 2 = 'other window'; 3 = 'service'; 4 = 'explorer'; 5 = 'console'; 1000 = 'critical' }

$results = New-Object System.Collections.Generic.List[object]
foreach ($p in $Path) {
    $full = (Resolve-Path -LiteralPath $p).ProviderPath
    $item = Get-Item -LiteralPath $full -Force
    $files = New-Object System.Collections.Generic.List[string]
    $truncated = $false
    if ($item.PSIsContainer) {
        foreach ($f in [IO.Directory]::EnumerateFiles($full, '*', [IO.SearchOption]::AllDirectories)) {
            if ($files.Count -ge $MaxFiles) { $truncated = $true; break }
            $files.Add($f)
        }
    } else {
        $files.Add($full)
    }

    $seen = @{}
    if ($files.Count -gt 0) {
        # Register in batches; Restart Manager accepts arrays of file names.
        for ($i = 0; $i -lt $files.Count; $i += 500) {
            $batch = $files.GetRange($i, [Math]::Min(500, $files.Count - $i)).ToArray()
            foreach ($l in [WasRestartManager]::GetLockers($batch)) {
                if ($seen.ContainsKey($l.ProcessId)) { continue }
                $seen[$l.ProcessId] = $true
                $proc = Get-Process -Id $l.ProcessId -ErrorAction SilentlyContinue
                $exe = $null
                if ($proc) { try { $exe = $proc.Path } catch { $exe = $null } }
                $type = $appTypes[[int]$l.ApplicationType]
                if (-not $type) { $type = [string]$l.ApplicationType }
                $results.Add([pscustomobject]@{
                    Target      = $full
                    ProcessId   = $l.ProcessId
                    ProcessName = $(if ($proc) { $proc.ProcessName } else { $null })
                    AppName     = $l.AppName
                    Type        = $type
                    ServiceName = $l.ServiceName
                    Executable  = $exe
                    Reason      = 'open handle'
                })
            }
        }
    }

    if ($item.PSIsContainer) {
        $prefix = $full.TrimEnd('\') + '\'
        foreach ($proc in (Get-Process -ErrorAction SilentlyContinue)) {
            $exe = $null
            try { $exe = $proc.Path } catch { continue }
            if ($exe -and $exe.StartsWith($prefix, [StringComparison]::OrdinalIgnoreCase) -and -not $seen.ContainsKey($proc.Id)) {
                $seen[$proc.Id] = $true
                $results.Add([pscustomobject]@{
                    Target = $full; ProcessId = $proc.Id; ProcessName = $proc.ProcessName; AppName = $proc.ProcessName
                    Type = 'executable inside folder'; ServiceName = ''; Executable = $exe; Reason = 'running from this folder'
                })
            }
        }
    }
    if ($truncated) { Write-Warning "Checked only the first $MaxFiles files under $full (use -MaxFiles)." }
}

if ($Json) {
    # Windows PowerShell 5.1 throws "Argument types do not match" for an empty array, so print it directly.
    if ($results.Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject $results.ToArray() -Depth 3 }
} elseif ($results.Count -eq 0) {
    Write-Output 'No process holds these files open (Restart Manager found none).'
} else {
    $results | Select-Object ProcessId, ProcessName, Type, Reason, Executable, Target
}
exit 0
