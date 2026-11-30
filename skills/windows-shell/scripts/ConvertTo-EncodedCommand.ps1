<#
.SYNOPSIS
Turns PowerShell code into a one-line  powershell -EncodedCommand ...  call that needs no quoting.

.DESCRIPTION
Passing PowerShell code with quotes, $ signs or pipes through Git Bash, cmd.exe or another program
mangles it. -EncodedCommand takes the code as Base64 of UTF-16LE, so nothing in between can touch it.
The generated command starts with $ProgressPreference = 'SilentlyContinue', which stops progress
records from leaking into captured output as "#< CLIXML" text.

.EXAMPLE
& .\ConvertTo-EncodedCommand.ps1 -Command 'Get-ChildItem -Filter "*.log" | Select-Object -First 3 Name'

.EXAMPLE
'Write-Output "hi"' | & .\ConvertTo-EncodedCommand.ps1 -Shell pwsh

.EXAMPLE
& .\ConvertTo-EncodedCommand.ps1 -Command '1 + 1' -Base64Only
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true)][string]$Command,
    # Which executable the generated line calls.
    [ValidateSet('powershell', 'pwsh')][string]$Shell = 'powershell',
    # Print only the Base64 payload.
    [switch]$Base64Only,
    # Do not prepend the $ProgressPreference line.
    [switch]$KeepProgress
)

process {
    $code = $Command
    if (-not $KeepProgress) { $code = "`$ProgressPreference = 'SilentlyContinue'; " + $code }
    $b64 = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($code))
    if ($Base64Only) {
        Write-Output $b64
    } else {
        Write-Output "$Shell -NoProfile -NonInteractive -EncodedCommand $b64"
    }
}
