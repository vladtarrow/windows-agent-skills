<#
.SYNOPSIS
Lists installed programs from the registry uninstall keys (machine 64-bit, machine 32-bit, current user),
optionally Store apps. Read-only and fast.

.DESCRIPTION
Never use Win32_Product (Get-WmiObject / Get-CimInstance Win32_Product) for this: enumerating it makes
Windows Installer run a consistency check on every MSI product, which is slow and can trigger repairs.

.EXAMPLE
& .\Get-InstalledSoftware.ps1 -Name python

.EXAMPLE
& .\Get-InstalledSoftware.ps1 -Name 'Visual C++*' -Json

.EXAMPLE
& .\Get-InstalledSoftware.ps1 -Name terminal -IncludeStore
#>
[CmdletBinding()]
param(
    # Wildcard or plain text matched against the display name (plain text means "contains").
    [string]$Name = '*',
    [switch]$IncludeStore,
    [switch]$Json
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Get-InstalledSoftware reads the Windows registry; this is not Windows.'
    exit 2
}

$pattern = $Name
if ($pattern -notmatch '[\*\?\[]') { $pattern = "*$pattern*" }

$sources = @(
    @{ Path = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'Machine'; Arch = '64-bit' },
    @{ Path = 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'Machine'; Arch = '32-bit' },
    @{ Path = 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall'; Scope = 'User'; Arch = '' }
)

$items = New-Object System.Collections.Generic.List[object]
foreach ($s in $sources) {
    if (-not (Test-Path -LiteralPath $s.Path)) { continue }
    foreach ($key in (Get-ChildItem -LiteralPath $s.Path -ErrorAction SilentlyContinue)) {
        $p = $null
        try { $p = Get-ItemProperty -LiteralPath $key.PSPath -ErrorAction Stop } catch { continue }
        $props = @($p.PSObject.Properties | ForEach-Object { $_.Name })
        if (-not ($props -contains 'DisplayName') -or -not $p.DisplayName) { continue }
        if (($props -contains 'SystemComponent') -and $p.SystemComponent -eq 1) { continue }
        if ($p.DisplayName -notlike $pattern) { continue }
        $get = { param($n) if ($props -contains $n) { [string]$p.$n } else { '' } }
        $items.Add([pscustomobject]@{
            Name = [string]$p.DisplayName; Version = (& $get 'DisplayVersion'); Publisher = (& $get 'Publisher')
            InstallDate = (& $get 'InstallDate'); Scope = $s.Scope; Arch = $s.Arch; Source = 'registry'
        })
    }
}

if ($IncludeStore) {
    try {
        foreach ($a in (Get-AppxPackage -ErrorAction Stop | Where-Object { $_.Name -like $pattern })) {
            $items.Add([pscustomobject]@{ Name = $a.Name; Version = [string]$a.Version; Publisher = $a.Publisher; InstallDate = ''; Scope = 'User'; Arch = [string]$a.Architecture; Source = 'store' })
        }
    } catch { Write-Warning "Store apps unavailable here: $($_.Exception.Message)" }
}

$sorted = @($items | Sort-Object Name, Version -Unique)
if ($Json) {
    if ($sorted.Count -eq 0) { '[]' } else { ConvertTo-Json -InputObject $sorted -Depth 3 }
} elseif ($sorted.Count -eq 0) {
    Write-Output "No installed program matches '$Name'."
} else {
    $sorted
}
exit 0
