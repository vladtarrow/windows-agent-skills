<#
.SYNOPSIS
Shows which process listens on (or uses) a TCP or UDP port: PID, name, executable path and command line.
Read-only. Answers "EADDRINUSE: address already in use :::3000".

.DESCRIPTION
Uses Get-NetTCPConnection / Get-NetUDPEndpoint, falling back to parsing `netstat -ano` (only its
language-independent columns). Command lines of other users' processes may be empty without admin.
Stopping the process is a separate decision: ask the user unless you started it.

.EXAMPLE
& .\Get-PortOwner.ps1 -Port 3000

.EXAMPLE
& .\Get-PortOwner.ps1 -Port 5432, 8080 -All -Json
#>
[CmdletBinding()]
param(
    # One or more ports; "3000,8080" (as powershell -File passes it) also works.
    [Parameter(Mandatory = $true, Position = 0)][string[]]$Port,
    [ValidateSet('TCP', 'UDP')][string]$Protocol = 'TCP',
    # Include established and other states, not only listeners.
    [switch]$All,
    [switch]$Json
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Get-PortOwner inspects Windows sockets; this is not Windows.'
    exit 2
}

$portList = @($Port | ForEach-Object { $_ -split ',' } | Where-Object { $_.Trim() } | ForEach-Object { [int]$_.Trim() })
$rows = New-Object System.Collections.Generic.List[object]
$useNetstat = $false
try {
    foreach ($p in $portList) {
        if ($Protocol -eq 'TCP') {
            $conns = @(Get-NetTCPConnection -LocalPort $p -ErrorAction SilentlyContinue)
            if (-not $All) { $conns = @($conns | Where-Object { [string]$_.State -eq 'Listen' }) }
            foreach ($c in $conns) { $rows.Add([pscustomobject]@{ Port = $p; Address = $c.LocalAddress; State = [string]$c.State; ProcessId = [int]$c.OwningProcess }) }
        } else {
            foreach ($c in @(Get-NetUDPEndpoint -LocalPort $p -ErrorAction SilentlyContinue)) { $rows.Add([pscustomobject]@{ Port = $p; Address = $c.LocalAddress; State = 'Bound'; ProcessId = [int]$c.OwningProcess }) }
        }
    }
} catch [System.Management.Automation.CommandNotFoundException] {
    $useNetstat = $true
}

if ($useNetstat) {
    $proto = $Protocol.ToLowerInvariant()
    foreach ($line in (& netstat.exe -ano -p $proto)) {
        $f = @(($line.Trim()) -split '\s+')
        if ($f.Count -lt 4 -or $f[0] -ne $Protocol) { continue }
        $local = $f[1]
        $portText = $local.Substring($local.LastIndexOf(':') + 1)
        $portNum = 0
        if (-not [int]::TryParse($portText, [ref]$portNum) -or ($portList -notcontains $portNum)) { continue }
        $procId = [int]$f[$f.Count - 1]
        $listening = ($Protocol -eq 'UDP') -or ($f[2] -match ':0$')
        if (-not $All -and -not $listening) { continue }
        $state = 'Bound'
        if ($Protocol -eq 'TCP') { $state = $f[3] }
        $rows.Add([pscustomobject]@{ Port = $portNum; Address = $local.Substring(0, $local.LastIndexOf(':')); State = $state; ProcessId = $procId })
    }
}

$result = New-Object System.Collections.Generic.List[object]
foreach ($r in ($rows | Sort-Object Port, ProcessId -Unique)) {
    $proc = Get-Process -Id $r.ProcessId -ErrorAction SilentlyContinue
    $cim = Get-CimInstance Win32_Process -Filter "ProcessId=$($r.ProcessId)" -ErrorAction SilentlyContinue
    $path = $null
    if ($cim) { $path = $cim.ExecutablePath }
    $cmdLine = $null
    if ($cim) { $cmdLine = $cim.CommandLine }
    $name = $null
    if ($proc) { $name = $proc.ProcessName }
    if ($r.ProcessId -eq 4) { $name = 'System (kernel, e.g. http.sys)' }
    $result.Add([pscustomobject]@{ Port = $r.Port; State = $r.State; Address = $r.Address; ProcessId = $r.ProcessId; Name = $name; Path = $path; CommandLine = $cmdLine })
}

if ($Json) {
    if ($result.Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject $result.ToArray() -Depth 3 }
} elseif ($result.Count -eq 0) {
    Write-Output "Nothing is using $Protocol port(s) $($portList -join ', ')$(if (-not $All) { ' (listening)' })."
} else {
    $result
}
exit 0
