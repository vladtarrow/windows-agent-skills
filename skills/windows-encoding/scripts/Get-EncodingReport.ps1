<#
.SYNOPSIS
Reports every encoding setting that decides whether text survives on this Windows machine. Read-only.

.DESCRIPTION
Shows the system ANSI and OEM code pages, the console code pages and PowerShell's $OutputEncoding
for the session that runs the script, PowerShell's file-writing defaults, encoding-related
environment variables, what Python uses when its output is captured, and git's file-name quoting.
Each line ends with OK or FIX plus the fix.

Run it with & in the session you want to inspect (a new powershell.exe has its own settings):
    & .\Get-EncodingReport.ps1

.EXAMPLE
& .\Get-EncodingReport.ps1 -Json
#>
[CmdletBinding()]
param(
    [switch]$Json,
    # Skip starting python and git.
    [switch]$NoProbe
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

if ([Environment]::OSVersion.Platform -ne [PlatformID]::Win32NT) {
    Write-Output 'Get-EncodingReport inspects Windows code pages; this is not Windows.'
    exit 2
}

$rows = New-Object System.Collections.Generic.List[object]
function Add-Row {
    param([string]$Item, $Value, [string]$Status, [string]$Fix = '')
    $rows.Add([pscustomobject]@{ Item = $Item; Value = [string]$Value; Status = $Status; Fix = $Fix })
}

$nls = Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage' -ErrorAction SilentlyContinue
$acp = $null; $oemcp = $null
if ($nls) { $acp = [string]$nls.ACP; $oemcp = [string]$nls.OEMCP }
if ($acp -eq '65001') {
    Add-Row 'System ANSI code page' $acp 'OK' 'System-wide UTF-8 (beta option) is on.'
} else {
    Add-Row 'System ANSI code page' $acp 'INFO' 'Default for files and non-Unicode programs; Python and many tools use it unless told otherwise.'
}
Add-Row 'System OEM code page' $oemcp 'INFO' 'Default console code page for new consoles.'

$outCp = $null; $inCp = $null
try { $outCp = [Console]::OutputEncoding.CodePage } catch { $outCp = 'no console' }
try { $inCp = [Console]::InputEncoding.CodePage } catch { $inCp = 'no console' }
if ($outCp -eq 65001) { Add-Row 'Console output code page' $outCp 'OK' }
else { Add-Row 'Console output code page' $outCp 'FIX' 'PowerShell decodes native output with this. Dot-source Enable-Utf8Session.ps1.' }
if ($inCp -eq 65001) { Add-Row 'Console input code page' $inCp 'OK' }
else { Add-Row 'Console input code page' $inCp 'FIX' 'Dot-source Enable-Utf8Session.ps1.' }

$oe = $OutputEncoding
if ($oe.CodePage -eq 65001) { Add-Row '$OutputEncoding (text piped to programs)' $oe.WebName 'OK' }
else { Add-Row '$OutputEncoding (text piped to programs)' $oe.WebName 'FIX' 'Non-ASCII text piped into programs becomes ?. Dot-source Enable-Utf8Session.ps1.' }

if ($PSVersionTable.PSEdition -eq 'Desktop') {
    Add-Row 'Set-Content / Add-Content default' 'ANSI code page' 'FIX' 'Pass -Encoding UTF8 (adds a BOM) or use [IO.File]::WriteAllText with UTF8Encoding($false).'
    Add-Row 'Out-File / > / Tee-Object default' 'UTF-16LE' 'FIX' 'Use Set-Content -Encoding UTF8 or Out-File -Encoding UTF8.'
    Add-Row 'Get-Content of BOM-less files' 'read as ANSI' 'FIX' 'Pass -Encoding UTF8.'
} else {
    Add-Row 'PowerShell 7 file default' 'utf8NoBOM' 'OK'
}
$defaults = @($PSDefaultParameterValues.Keys | Where-Object { $_ -like '*:Encoding' })
if ($defaults.Count -gt 0) {
    $pairs = $defaults | ForEach-Object { "$_=$($PSDefaultParameterValues[$_])" }
    Add-Row 'PSDefaultParameterValues encoding overrides' ($pairs -join '; ') 'INFO' 'These change cmdlet defaults in this session only.'
}

foreach ($name in @('PYTHONUTF8', 'PYTHONIOENCODING', 'PYTHONLEGACYWINDOWSSTDIO', 'LANG', 'LC_ALL', 'LESSCHARSET')) {
    $v = [Environment]::GetEnvironmentVariable($name)
    if ($name -eq 'PYTHONUTF8') {
        if ($v -eq '1') { Add-Row "env $name" $v 'OK' }
        else { Add-Row "env $name" '(unset)' 'FIX' 'Set $env:PYTHONUTF8 = ''1'' (or run python -X utf8) so print() and open() use UTF-8.' }
    } elseif ($v) {
        Add-Row "env $name" $v 'INFO'
    }
}

if (-not $NoProbe) {
    $py = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
    if ($py) {
        try {
            $probe = & $py.Source -c 'import sys, locale; print(sys.stdout.encoding, locale.getpreferredencoding(False), sys.flags.utf8_mode)' 2>$null
            $parts = "$probe".Split(' ')
            if ($parts.Count -ge 3) {
                $status = 'OK'; $fix = ''
                if ($parts[0].ToLowerInvariant() -notin @('utf-8', 'utf8')) {
                    $status = 'FIX'; $fix = 'Captured print() output will raise UnicodeEncodeError for characters outside this code page. Set PYTHONUTF8=1.'
                }
                Add-Row 'Python stdout when captured' $parts[0] $status $fix
                $status = 'OK'; $fix = ''
                if ($parts[1].ToLowerInvariant() -notin @('utf-8', 'utf8')) {
                    $status = 'FIX'; $fix = 'open() without encoding= uses this. Always pass encoding=''utf-8''.'
                }
                Add-Row 'Python default file encoding' $parts[1] $status $fix
            }
        } catch {
            Add-Row 'Python probe' 'failed' 'INFO' $_.Exception.Message
        }
    } else {
        Add-Row 'Python probe' 'python not found (or only the Store alias)' 'INFO'
    }

    $git = Get-Command git -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($git) {
        $qp = & $git.Source config --get core.quotepath 2>$null
        if ("$qp" -eq 'false') { Add-Row 'git core.quotepath' 'false' 'OK' }
        else { Add-Row 'git core.quotepath' $(if ($qp) { $qp } else { '(default true)' }) 'FIX' 'Non-ASCII file names print as octal escapes. git config --global core.quotepath false (ask the user first).' }
    }
}

if ($Json) {
    $rows | ConvertTo-Json
    exit 0
}
foreach ($r in $rows) {
    $line = '{0,-5} {1,-42} {2}' -f $r.Status, $r.Item, $r.Value
    Write-Output $line
    if ($r.Fix -and $r.Status -ne 'OK') { Write-Output ('      -> ' + $r.Fix) }
}
exit 0
