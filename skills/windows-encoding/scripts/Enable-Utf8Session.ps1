<#
.SYNOPSIS
Makes the current PowerShell session UTF-8 end to end. Dot-source it. Changes only this process and its console window; no system settings.

.DESCRIPTION
Sets, for this process (the code pages also apply to the console window it is attached to,
so a parent cmd.exe in the same window stays at 65001 afterwards):
  [Console]::OutputEncoding and InputEncoding  -> UTF-8 (what chcp 65001 does; PowerShell then decodes
                                                  native output as UTF-8, and child consoles inherit it)
  $OutputEncoding                              -> UTF-8 without BOM (text piped into native programs)
  $env:PYTHONUTF8 = 1, $env:PYTHONIOENCODING = utf-8  (Python print(), open() and pipes use UTF-8)
With -FileDefaults it also makes Out-File, Set-Content, Add-Content, Tee-Object and Export-Csv write
UTF-8 by default. In Windows PowerShell 5.1 that UTF-8 has a BOM; PowerShell 7 already writes UTF-8
without BOM.

.EXAMPLE
. .\Enable-Utf8Session.ps1

.EXAMPLE
. .\Enable-Utf8Session.ps1 -FileDefaults -Quiet
#>
[CmdletBinding()]
param(
    [switch]$FileDefaults,
    [switch]$Quiet
)

$utf8NoBom = New-Object System.Text.UTF8Encoding $false
$changes = New-Object System.Collections.Generic.List[string]

try {
    if ([Console]::OutputEncoding.CodePage -ne 65001) { $changes.Add("console output code page $([Console]::OutputEncoding.CodePage) -> 65001") }
    [Console]::OutputEncoding = $utf8NoBom
} catch { $changes.Add('console output code page: no console attached, skipped') }
try {
    if ([Console]::InputEncoding.CodePage -ne 65001) { $changes.Add("console input code page $([Console]::InputEncoding.CodePage) -> 65001") }
    [Console]::InputEncoding = $utf8NoBom
} catch { $changes.Add('console input code page: no console attached, skipped') }

if ($global:OutputEncoding.CodePage -ne 65001) { $changes.Add("`$OutputEncoding $($global:OutputEncoding.WebName) -> utf-8") }
$global:OutputEncoding = $utf8NoBom

if ($env:PYTHONUTF8 -ne '1') { $changes.Add('PYTHONUTF8 -> 1') }
$env:PYTHONUTF8 = '1'
if ($env:PYTHONIOENCODING -ne 'utf-8') { $changes.Add('PYTHONIOENCODING -> utf-8') }
$env:PYTHONIOENCODING = 'utf-8'

if ($FileDefaults) {
    $value = 'utf8NoBOM'
    if ($PSVersionTable.PSEdition -eq 'Desktop') { $value = 'UTF8' }
    foreach ($cmd in @('Out-File', 'Set-Content', 'Add-Content', 'Tee-Object', 'Export-Csv')) {
        if ($PSVersionTable.PSEdition -eq 'Desktop' -and $cmd -eq 'Tee-Object') { continue }  # 5.1 Tee-Object has no -Encoding
        $global:PSDefaultParameterValues["$($cmd):Encoding"] = $value
    }
    $changes.Add("file cmdlets default to $value")
}

if (-not $Quiet) {
    if ($changes.Count -eq 0) { Write-Output 'Session already UTF-8.' }
    else { foreach ($c in $changes) { Write-Output "utf-8 session: $c" } }
}
