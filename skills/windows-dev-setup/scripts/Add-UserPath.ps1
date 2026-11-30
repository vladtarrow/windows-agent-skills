<#
.SYNOPSIS
Adds (or removes) a folder in the current user's PATH without admin rights and without the damage
`setx PATH` does. Changes a persistent setting: ask the user first. Supports -WhatIf.

.DESCRIPTION
`setx PATH "%PATH%;C:\new"` truncates the value to 1024 characters and copies the machine PATH into the
user PATH. [Environment]::SetEnvironmentVariable(..., 'User') in Windows PowerShell 5.1 stores the value
as REG_SZ, so entries such as %USERPROFILE%\bin stop expanding. This script:
  - edits only HKCU\Environment\Path, keeping it REG_EXPAND_SZ and keeping %VARIABLES% unexpanded;
  - skips folders that are already present (case-insensitive, trailing backslash ignored);
  - refuses folders that do not exist unless -Force;
  - updates $env:Path of the current session too;
  - notifies Windows so newly started programs see the change (running programs keep their old PATH).

.EXAMPLE
& .\Add-UserPath.ps1 -Path "$env:LOCALAPPDATA\Programs\mytool" -WhatIf

.EXAMPLE
& .\Add-UserPath.ps1 -Path "$env:LOCALAPPDATA\Programs\mytool" -Prepend

.EXAMPLE
& .\Add-UserPath.ps1 -Path "$env:LOCALAPPDATA\Programs\oldtool" -Remove
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Path,
    [switch]$Prepend,
    [switch]$Remove,
    [switch]$Force,
    # Registry key under HKCU that holds the variable. Tests point this at a scratch key.
    [string]$RegistryKey = 'Environment',
    [switch]$NoBroadcast
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Add-UserPath edits the Windows registry; this is not Windows.'
    exit 2
}

function Get-Normalized {
    param([string]$Entry)
    return [Environment]::ExpandEnvironmentVariables($Entry).Trim().TrimEnd('\').ToLowerInvariant()
}

$target = $Path.Trim().TrimEnd('\')
if ($target -match '^[A-Za-z]:$') { $target += '\' }   # keep C:\ absolute, not drive-relative C:
if (-not $Remove -and -not $Force -and -not (Test-Path -LiteralPath ([Environment]::ExpandEnvironmentVariables($target)) -PathType Container)) {
    throw "Folder does not exist: $target (use -Force to add it anyway)"
}

$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey($RegistryKey, $true)
if (-not $key) { $key = [Microsoft.Win32.Registry]::CurrentUser.CreateSubKey($RegistryKey) }
try {
    $old = [string]$key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    $kind = [Microsoft.Win32.RegistryValueKind]::ExpandString
    if ($key.GetValueNames() -contains 'Path') {
        $existingKind = $key.GetValueKind('Path')
        # Keep REG_SZ only if nothing in the new value needs expanding.
        if ($existingKind -eq [Microsoft.Win32.RegistryValueKind]::String -and ($old + ';' + $target) -notmatch '%') { $kind = $existingKind }
    }
    $entries = New-Object System.Collections.Generic.List[string]
    foreach ($e in $old.Split(';')) { if ($e.Trim() -ne '') { $entries.Add($e.Trim()) } }
    $want = Get-Normalized $target
    $present = @($entries | Where-Object { (Get-Normalized $_) -eq $want })

    if ($Remove) {
        if ($present.Count -eq 0) { Write-Output "Not in user PATH: $target"; exit 0 }
        $newEntries = @($entries | Where-Object { (Get-Normalized $_) -ne $want })
    } else {
        if ($present.Count -gt 0) { Write-Output "Already in user PATH: $target"; exit 0 }
        if ($Prepend) { $newEntries = @($target) + @($entries) } else { $newEntries = @($entries) + @($target) }
    }
    $new = ($newEntries -join ';')
    $action = 'add'
    if ($Remove) { $action = 'remove' }
    if (-not $PSCmdlet.ShouldProcess("HKCU\$RegistryKey\Path", "$action '$target' (new length $($new.Length))")) {
        Write-Output "Current: $old"
        Write-Output "New:     $new"
        exit 0
    }
    $key.SetValue('Path', $new, $kind)
} finally {
    $key.Close()
}

# Current session
$sessionEntries = @($env:Path.Split(';') | Where-Object { $_ -ne '' })
if ($Remove) {
    $env:Path = (@($sessionEntries | Where-Object { (Get-Normalized $_) -ne $want }) -join ';')
} elseif (@($sessionEntries | Where-Object { (Get-Normalized $_) -eq $want }).Count -eq 0) {
    $expandedTarget = [Environment]::ExpandEnvironmentVariables($target)
    if ($Prepend) { $env:Path = "$expandedTarget;$env:Path" } else { $env:Path = "$env:Path;$expandedTarget" }
}

if (-not $NoBroadcast) {
    if (-not ('WasEnvBroadcast' -as [type])) {
        Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
public static class WasEnvBroadcast {
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);
    public static void Notify() {
        UIntPtr result;
        SendMessageTimeout(new IntPtr(0xffff), 0x001A, UIntPtr.Zero, "Environment", 0x0002, 3000, out result);
    }
}
'@
    }
    [WasEnvBroadcast]::Notify()
}
Write-Output "User PATH updated ($action $target). Open a new terminal for other programs to see it."
exit 0
