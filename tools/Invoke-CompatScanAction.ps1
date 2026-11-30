<#
.SYNOPSIS
GitHub Action entry point: runs Find-PosixAssumptions.ps1 and turns its findings into workflow
annotations, step outputs and a job summary. Works on Windows PowerShell 5.1 and PowerShell 7,
on Windows, Linux and macOS runners.

.DESCRIPTION
error findings become ::error annotations, warn findings ::warning, info findings ::notice.
Outputs (written to $env:GITHUB_OUTPUT when set): errors, warnings, notices, total.
Exit code 1 when a finding at or above -FailOn exists (none never fails).

.EXAMPLE
& .\tools\Invoke-CompatScanAction.ps1 -Path . -FailOn error -Exclude 'fixtures,examples'
#>
[CmdletBinding()]
param(
    [string]$Path = '.',
    [ValidateSet('none', 'error', 'warn', 'info')][string]$FailOn = 'none',
    # Extra folder names to skip, comma-separated.
    [string]$Exclude = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$scanner = Join-Path (Join-Path (Join-Path (Join-Path (Split-Path -Parent $PSScriptRoot) 'skills') 'port-to-windows') 'scripts') 'Find-PosixAssumptions.ps1'
$root = (Resolve-Path -LiteralPath $Path).ProviderPath
$workspace = $env:GITHUB_WORKSPACE
if (-not $workspace) { $workspace = (Get-Location).ProviderPath }
$workspace = (Resolve-Path -LiteralPath $workspace).ProviderPath

# Prefix that turns scanner paths (relative to $root) into workspace-relative paths for annotations.
$prefix = ''
if ($root.StartsWith($workspace, [StringComparison]::OrdinalIgnoreCase) -and $root.Length -gt $workspace.Length) {
    $prefix = $root.Substring($workspace.Length).TrimStart('\', '/').Replace('\', '/') + '/'
}

$json = & $scanner -Path $root -ExtraExcludeDir $Exclude -Json
$findings = @(($json -join "`n") | ConvertFrom-Json | ForEach-Object { $_ })

function ConvertTo-AnnotationData { param([string]$s) return $s.Replace('%', '%25').Replace("`r", '%0D').Replace("`n", '%0A') }
function ConvertTo-AnnotationProperty { param([string]$s) return (ConvertTo-AnnotationData $s).Replace(':', '%3A').Replace(',', '%2C') }

$kind = @{ error = 'error'; warn = 'warning'; info = 'notice' }
foreach ($f in $findings) {
    $props = 'file=' + (ConvertTo-AnnotationProperty ($prefix + $f.File))
    if ([int]$f.Line -gt 0) { $props += ',line=' + [int]$f.Line }
    $props += ',title=' + (ConvertTo-AnnotationProperty ("windows-compat: " + $f.Rule))
    Write-Output ('::' + $kind[[string]$f.Severity] + ' ' + $props + '::' + (ConvertTo-AnnotationData ("$($f.Text) -- fix: $($f.Fix)")))
}

$errors = @($findings | Where-Object { $_.Severity -eq 'error' }).Count
$warnings = @($findings | Where-Object { $_.Severity -eq 'warn' }).Count
$notices = @($findings | Where-Object { $_.Severity -eq 'info' }).Count
$summary = "windows-compat scan of $(Split-Path -Leaf $root): $errors error, $warnings warn, $notices info"
Write-Output $summary

$utf8 = New-Object System.Text.UTF8Encoding $false
if ($env:GITHUB_OUTPUT) {
    [IO.File]::AppendAllText($env:GITHUB_OUTPUT, "errors=$errors`nwarnings=$warnings`nnotices=$notices`ntotal=$($findings.Count)`n", $utf8)
}
if ($env:GITHUB_STEP_SUMMARY) {
    $md = New-Object System.Text.StringBuilder
    [void]$md.AppendLine("### $summary").AppendLine().AppendLine('| Severity | Rule | Location | Fix |').AppendLine('|---|---|---|---|')
    foreach ($f in ($findings | Select-Object -First 200)) {
        $loc = $prefix + $f.File
        if ([int]$f.Line -gt 0) { $loc += ":$($f.Line)" }
        [void]$md.AppendLine("| $($f.Severity) | $($f.Rule) | ``$loc`` | $(([string]$f.Fix).Replace('|', '\|')) |")
    }
    [IO.File]::AppendAllText($env:GITHUB_STEP_SUMMARY, $md.ToString(), $utf8)
}

$order = @{ error = 0; warn = 1; info = 2 }
if ($FailOn -ne 'none') {
    $limit = $order[$FailOn]
    if (@($findings | Where-Object { $order[[string]$_.Severity] -le $limit }).Count -gt 0) {
        Write-Output "Failing: findings at or above '$FailOn'."
        exit 1
    }
}
exit 0
