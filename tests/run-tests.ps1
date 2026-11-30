<#
.SYNOPSIS
Runs the repository tests with plain PowerShell (no Pester).

.DESCRIPTION
Discovers tests/*.Tests.ps1, runs every Test block and prints PASS/FAIL/SKIP lines plus a summary.
Exit code 0 when nothing failed, 1 otherwise. Works on Windows PowerShell 5.1 and PowerShell 7,
on Windows and Linux (Windows-only tests are skipped elsewhere).

.EXAMPLE
powershell -NoProfile -ExecutionPolicy Bypass -File tests\run-tests.ps1

.EXAMPLE
pwsh -NoProfile -File tests/run-tests.ps1 -File encoding
#>
[CmdletBinding()]
param(
    # Only run test files whose name contains this text, e.g. 'encoding'.
    [string]$File = '',
    # Only run tests whose name matches this wildcard.
    [string]$Name = '*'
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'

. (Join-Path $PSScriptRoot 'TestHelpers.ps1')
$script:NameFilter = $Name

$started = Get-Date
$testFiles = @(Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1' | Where-Object { $_.Name -like "*$File*" } | Sort-Object Name)
if ($testFiles.Count -eq 0) { throw "No test files match '$File'." }

try {
    foreach ($tf in $testFiles) {
        $script:CurrentFile = $tf.Name -replace '\.Tests\.ps1$', ''
        . $tf.FullName
    }
} finally {
    Remove-TestDirs
}

$passed = @($script:Results | Where-Object { $_.Status -eq 'PASS' }).Count
$failed = @($script:Results | Where-Object { $_.Status -eq 'FAIL' }).Count
$skipped = @($script:Results | Where-Object { $_.Status -eq 'SKIP' }).Count
$elapsed = [math]::Round(((Get-Date) - $started).TotalSeconds, 1)
$os = 'Linux/macOS'
if (Test-OnWindows) { $os = 'Windows ' + [Environment]::OSVersion.Version.ToString() }
$edition = 'PowerShell'
if ($PSVersionTable.PSEdition -eq 'Desktop') { $edition = 'Windows PowerShell' }

Write-Host '----------------------------------------------------------------'
if ($failed -gt 0) {
    Write-Host 'Failed tests:'
    $script:Results | Where-Object { $_.Status -eq 'FAIL' } | ForEach-Object {
        Write-Host "  $($_.Name) -- $($_.Message)"
        if ($env:GITHUB_ACTIONS -eq 'true') {
            # Workflow annotations are visible on the run page without signing in.
            $msg = ($_.Message -replace '%', '%25' -replace "`r", '' -replace "`n", '%0A')
            if ($msg.Length -gt 900) { $msg = $msg.Substring(0, 900) + '...' }
            Write-Host "::error title=$($edition) $($PSVersionTable.PSVersion) $($_.Name -replace '[,:]', ' ')::$msg"
        }
    }
}
Write-Host ("{0} {1} on {2}: {3} passed, {4} failed, {5} skipped ({6} s)" -f $edition, $PSVersionTable.PSVersion, $os, $passed, $failed, $skipped, $elapsed)
if ($failed -gt 0) { exit 1 }
exit 0
