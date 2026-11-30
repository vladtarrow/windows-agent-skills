<#
.SYNOPSIS
Shows which shells exist on this Windows machine and how the current PowerShell behaves. Read-only.

.DESCRIPTION
Reports the PowerShell edition and version, whether && and || work, how native arguments are passed,
console code pages, the effective execution policy, admin status, and where powershell, pwsh, cmd,
Git Bash and WSL live. It also says what a bare `bash` resolves to, because on many machines it is
the WSL launcher (C:\Windows\System32\bash.exe), not Git Bash.
Works on Windows PowerShell 5.1 and PowerShell 7. Changes nothing.

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File Get-ShellInfo.ps1

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File Get-ShellInfo.ps1 -Json
#>
[CmdletBinding()]
param(
    # Print JSON instead of a text list.
    [switch]$Json
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Get-ShellInfo inspects native Windows shells; this is not Windows.'
    exit 2
}

function Get-FirstCommandPath {
    param([string]$Name)
    $c = Get-Command $Name -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($c) { return $c.Source }
    return $null
}

function Get-GitBashPath {
    $git = Get-FirstCommandPath 'git.exe'
    $candidates = New-Object System.Collections.Generic.List[string]
    if ($git) {
        # ...\Git\cmd\git.exe or ...\Git\mingw64\bin\git.exe
        $dir = Split-Path -Parent $git
        for ($i = 0; $i -lt 3; $i++) {
            $candidates.Add((Join-Path $dir 'bin\bash.exe'))
            $dir = Split-Path -Parent $dir
            if (-not $dir) { break }
        }
    }
    $candidates.Add((Join-Path $env:ProgramFiles 'Git\bin\bash.exe'))
    if ($env:LOCALAPPDATA) { $candidates.Add((Join-Path $env:LOCALAPPDATA 'Programs\Git\bin\bash.exe')) }
    foreach ($c in $candidates) {
        if ($c -and (Test-Path -LiteralPath $c)) { return (Get-Item -LiteralPath $c).FullName }
    }
    return $null
}

function Get-BashKind {
    param([string]$Path)
    if (-not $Path) { return 'not found' }
    $p = $Path.ToLowerInvariant()
    if ($p.EndsWith('\windows\system32\bash.exe') -or $p.Contains('\windowsapps\')) { return 'WSL launcher' }
    if ($p.Contains('\git\')) { return 'Git Bash' }
    if ($p.Contains('msys') -or $p.Contains('cygwin')) { return 'MSYS2/Cygwin bash' }
    return 'unknown bash'
}

$principal = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
$isAdmin = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

$argPassing = 'Legacy (embedded double quotes are dropped)'
$apVar = Get-Variable -Name PSNativeCommandArgumentPassing -ErrorAction SilentlyContinue
if ($apVar) { $argPassing = [string]$apVar.Value }

$pwsh = Get-FirstCommandPath 'pwsh.exe'
$pwshVersion = $null
if ($pwsh) {
    try { $pwshVersion = (Get-Item -LiteralPath $pwsh).VersionInfo.ProductVersion } catch { $pwshVersion = 'unknown' }
}

$bashOnPath = Get-FirstCommandPath 'bash.exe'
$gitBash = Get-GitBashPath
$wsl = Join-Path $env:SystemRoot 'System32\wsl.exe'

$info = [ordered]@{
    PowerShellEdition      = [string]$PSVersionTable.PSEdition
    PowerShellVersion      = $PSVersionTable.PSVersion.ToString()
    AndAndSupported        = ($PSVersionTable.PSVersion.Major -ge 7)
    NativeArgumentPassing  = $argPassing
    ConsoleOutputCodePage  = [Console]::OutputEncoding.CodePage
    ConsoleInputCodePage   = [Console]::InputEncoding.CodePage
    OutputEncodingToNative = $OutputEncoding.WebName
    ExecutionPolicy        = [string](Get-ExecutionPolicy)
    IsAdmin                = $isAdmin
    WindowsVersion         = [Environment]::OSVersion.Version.ToString()
    PowerShell51           = (Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe')
    Pwsh                   = $pwsh
    PwshVersion            = $pwshVersion
    Cmd                    = $env:ComSpec
    GitBash                = $gitBash
    BareBashResolvesTo     = $bashOnPath
    BareBashKind           = (Get-BashKind $bashOnPath)
    WslInstalled           = (Test-Path -LiteralPath $wsl)
}

if ($Json) {
    $info | ConvertTo-Json
    exit 0
}

$hints = New-Object System.Collections.Generic.List[string]
if (-not $info.AndAndSupported) { $hints.Add('No && or || here: use  a; if ($LASTEXITCODE -eq 0) { b }  after native commands.') }
if ($argPassing -like 'Legacy*') { $hints.Add('Arguments with embedded double quotes reach native programs without the quotes; use Invoke-Native.ps1 or a file.') }
if ($info.BareBashKind -eq 'WSL launcher') { $hints.Add('"bash" starts WSL, not Git Bash. Call Git Bash by full path: ' + $(if ($gitBash) { "`"$gitBash`"" } else { '(Git Bash not found)' })) }
if ($info.ConsoleOutputCodePage -ne 65001) { $hints.Add("Console code page is $($info.ConsoleOutputCodePage), not UTF-8: see the windows-encoding skill.") }
if ($info.ExecutionPolicy -in @('Restricted', 'AllSigned', 'Undefined')) { $hints.Add('Script files may be blocked: run them with  powershell -ExecutionPolicy Bypass -File <script.ps1>.') }

foreach ($k in $info.Keys) {
    $v = $info[$k]
    if ($null -eq $v) { $v = '-' }
    Write-Output ('{0,-24} {1}' -f $k, $v)
}
if ($hints.Count -gt 0) {
    Write-Output ''
    Write-Output 'Hints:'
    foreach ($h in $hints) { Write-Output "  - $h" }
}
exit 0
