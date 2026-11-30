<#
.SYNOPSIS
Reads recent Windows event log entries (errors by default) in a compact, agent-friendly form. Read-only.

.DESCRIPTION
Wraps Get-WinEvent -FilterHashtable, which is fast and works in Windows PowerShell 5.1 and PowerShell 7
(Get-EventLog does not exist in PowerShell 7). "No events were found" is treated as an empty result,
not an error. The Security log needs admin; this script says so instead of failing.

.EXAMPLE
& .\Get-RecentEvents.ps1

.EXAMPLE
& .\Get-RecentEvents.ps1 -LogName Application -Level Error, Warning -Hours 72 -Max 30

.EXAMPLE
& .\Get-RecentEvents.ps1 -LogName System -Id 41, 6008 -Hours 720
#>
[CmdletBinding()]
param(
    [string[]]$LogName = @('System', 'Application'),
    # Any of: Critical, Error, Warning, Information, Verbose.
    [string[]]$Level = @('Critical', 'Error'),
    [int]$Hours = 24,
    [string[]]$Id,
    [string]$ProviderName,
    [int]$Max = 50,
    [switch]$Json
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Get-RecentEvents reads Windows event logs; this is not Windows.'
    exit 2
}

$levelMap = @{ Critical = 1; Error = 2; Warning = 3; Information = 4; Verbose = 5 }
# powershell -File passes "-Level Error,Warning" as one string; split such lists.
$LogName = @($LogName | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
$Level = @($Level | ForEach-Object { $_ -split ',' } | ForEach-Object { $_.Trim() } | Where-Object { $_ })
foreach ($l in $Level) { if (-not $levelMap.ContainsKey($l)) { throw "Unknown level '$l'. Use: Critical, Error, Warning, Information, Verbose" } }
$idList = @()
if ($Id) { $idList = @($Id | ForEach-Object { $_ -split ',' } | Where-Object { $_.Trim() } | ForEach-Object { [int]$_.Trim() }) }
$events = New-Object System.Collections.Generic.List[object]
$notes = New-Object System.Collections.Generic.List[string]
foreach ($log in $LogName) {
    $filter = @{ LogName = $log; StartTime = (Get-Date).AddHours(-$Hours); Level = @($Level | ForEach-Object { $levelMap[$_] }) }
    if ($idList.Count -gt 0) { $filter['Id'] = $idList }
    if ($ProviderName) { $filter['ProviderName'] = $ProviderName }
    try {
        foreach ($e in (Get-WinEvent -FilterHashtable $filter -MaxEvents $Max -ErrorAction Stop)) { $events.Add($e) }
    } catch {
        $fq = [string]$_.FullyQualifiedErrorId
        if ($fq -like 'NoMatchingEventsFound*') { continue }
        # Non-admin reads of the Security log fail with LogInfoUnavailable (measured) or UnauthorizedAccess.
        if ($_.Exception -is [UnauthorizedAccessException] -or $fq -like '*UnauthorizedAccess*' -or $fq -like 'LogInfoUnavailable*') { $notes.Add("$($log): not readable without admin (or the log does not exist)"); continue }
        $notes.Add("$($log): $($_.Exception.Message)")
    }
}

$out = @($events | Sort-Object TimeCreated -Descending | Select-Object -First $Max | ForEach-Object {
    $msg = ''
    if ($_.Message) { $msg = ($_.Message -split "`r?`n")[0] }
    if ($msg.Length -gt 300) { $msg = $msg.Substring(0, 300) + '...' }
    [pscustomobject]@{ Time = $_.TimeCreated.ToString('s'); Log = $_.LogName; Level = $_.LevelDisplayName; Source = $_.ProviderName; Id = $_.Id; Message = $msg }
})

if ($Json) {
    ConvertTo-Json -InputObject ([pscustomobject]@{ Events = $out; Notes = @($notes) }) -Depth 3
} else {
    if ($out.Count -eq 0) { Write-Output "No matching events in the last $Hours hours." } else { $out }
    foreach ($n in $notes) { Write-Warning $n }
}
exit 0
