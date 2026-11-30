<#
.SYNOPSIS
Runs a native program with exact arguments and captures stdout, stderr and the exit code.

.DESCRIPTION
Windows PowerShell 5.1 (and PowerShell 7.0-7.2) rebuild the command line for native programs and drop
embedded double quotes: the argument 'say "hi"' arrives as  say hi. This script quotes every argument
with the Microsoft C runtime rules that most Windows programs parse, starts the program without a shell,
decodes its output with the encoding you choose (UTF-8 by default), and never turns stderr into
PowerShell error records.

Batch files (.cmd/.bat, including the npm, npx, yarn and pnpm shims) are run through cmd.exe, which
re-parses the line. Arguments containing cmd metacharacters (" % ! & | < > ^ or line breaks) are
refused for batch files instead of being passed in an unsafe or mangled form.

Output: stdout text goes to the pipeline, stderr text to the error console stream, and the script exits
with the program's exit code (so $LASTEXITCODE is set). With -PassThru it returns one object instead.

.EXAMPLE
& .\Invoke-Native.ps1 git @('commit', '-m', 'Fix "quoted" words')

.EXAMPLE
$r = & .\Invoke-Native.ps1 python @('-c', 'print(1)') -PassThru; $r.ExitCode; $r.StdOut

.EXAMPLE
& .\Invoke-Native.ps1 node @('-p', '"a b"') -ShowCommandLine
#>
[CmdletBinding()]
param(
    # Program name (looked up on PATH, PATHEXT applies) or full path.
    [Parameter(Mandatory = $true, Position = 0)][string]$FilePath,
    # Arguments, passed exactly as given.
    [Parameter(Position = 1)][AllowEmptyString()][string[]]$ArgumentList = @(),
    [string]$WorkingDirectory = '',
    # Encoding used to decode the program's stdout and stderr: a name (utf-8) or a code page (866, 1251, 437).
    [string]$Encoding = 'utf-8',
    # Text written to the program's stdin (UTF-8). stdin is closed afterwards.
    [string]$InputText = $null,
    # Kill the program if it runs longer than this many seconds. 0 means no limit.
    [int]$TimeoutSeconds = 0,
    # Return an object with ExitCode, StdOut, StdErr, CommandLine instead of streaming text.
    [switch]$PassThru,
    # Only print the command line that would be run.
    [switch]$ShowCommandLine
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function ConvertTo-CrtArgument {
    # Quote one argument so that CommandLineToArgvW and the MS C runtime parse it back unchanged.
    param([AllowEmptyString()][string]$Value)
    if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $slashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq '\') { $slashes++; continue }
        if ($ch -eq '"') {
            [void]$sb.Append('\', (2 * $slashes) + 1)
            [void]$sb.Append('"')
            $slashes = 0
            continue
        }
        if ($slashes -gt 0) { [void]$sb.Append('\', $slashes); $slashes = 0 }
        [void]$sb.Append($ch)
    }
    if ($slashes -gt 0) { [void]$sb.Append('\', 2 * $slashes) }
    [void]$sb.Append('"')
    return $sb.ToString()
}

$onWindows = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
if (-not $WorkingDirectory) { $WorkingDirectory = (Get-Location).ProviderPath }

# Resolve the program the way PowerShell would (PATH + PATHEXT), so npm finds npm.cmd.
$resolved = $FilePath
if (-not [IO.Path]::IsPathRooted($FilePath)) {
    $cmd = Get-Command $FilePath -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $cmd) { throw "Program not found on PATH: $FilePath" }
    $resolved = $cmd.Source
}

$extension = [IO.Path]::GetExtension($resolved).ToLowerInvariant()
$isBatch = $onWindows -and ($extension -eq '.cmd' -or $extension -eq '.bat')

$quotedArgs = @()
foreach ($a in $ArgumentList) {
    if ($isBatch -and $a -match '["%!&|<>^\r\n]') {
        throw "Refusing to pass an argument with cmd metacharacters to batch file $([IO.Path]::GetFileName($resolved)): $a  (write the value to a file or an environment variable instead)"
    }
    $quotedArgs += (ConvertTo-CrtArgument $a)
}
$argumentString = $quotedArgs -join ' '

if ($isBatch) {
    $exe = $env:ComSpec
    if (-not $exe) { $exe = 'cmd.exe' }
    # /d: skip AutoRun, /s: strip the outer quotes, /c: run and exit.
    $arguments = '/d /s /c "' + (ConvertTo-CrtArgument $resolved) + ' ' + $argumentString + '"'
} else {
    $exe = $resolved
    $arguments = $argumentString
}
$commandLine = (ConvertTo-CrtArgument $exe) + ' ' + $arguments

if ($ShowCommandLine) {
    Write-Output $commandLine.TrimEnd()
    exit 0
}

$psi = New-Object System.Diagnostics.ProcessStartInfo
$psi.FileName = $exe
$psi.Arguments = $arguments
$psi.WorkingDirectory = $WorkingDirectory
$psi.UseShellExecute = $false
$psi.CreateNoWindow = $true
$psi.RedirectStandardOutput = $true
$psi.RedirectStandardError = $true
$psi.RedirectStandardInput = $true
if ($Encoding -match '^\d+$') {
    $decoder = [Text.Encoding]::GetEncoding([int]$Encoding)
} else {
    $decoder = [Text.Encoding]::GetEncoding($Encoding)
}
$psi.StandardOutputEncoding = $decoder
$psi.StandardErrorEncoding = $decoder

# .NET Framework (Windows PowerShell 5.1) writes a UTF-8 BOM into a redirected stdin when the console
# input code page is 65001. Swap in a BOM-less UTF-8 encoding while the process starts.
$savedInputEncoding = $null
if ($PSVersionTable.PSEdition -eq 'Desktop') {
    try {
        if ([Console]::InputEncoding.GetPreamble().Length -gt 0) {
            $savedInputEncoding = [Console]::InputEncoding
            [Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false
        }
    } catch { $savedInputEncoding = $null }
}
try {
    $process = [Diagnostics.Process]::Start($psi)
} finally {
    if ($savedInputEncoding) { try { [Console]::InputEncoding = $savedInputEncoding } catch { } }
}
$stdoutTask = $process.StandardOutput.ReadToEndAsync()
$stderrTask = $process.StandardError.ReadToEndAsync()
if ($InputText) {
    $bytes = (New-Object System.Text.UTF8Encoding $false).GetBytes($InputText)
    $process.StandardInput.BaseStream.Write($bytes, 0, $bytes.Length)
}
$process.StandardInput.Close()

$timedOut = $false
if ($TimeoutSeconds -gt 0) {
    if (-not $process.WaitForExit($TimeoutSeconds * 1000)) {
        $timedOut = $true
        # Kill the whole tree: for .cmd shims the real work runs in a grandchild of cmd.exe,
        # which would otherwise keep running and keep our output pipes open.
        if ($onWindows) {
            try { $null = & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $process.Id 2>&1 } catch { }
        }
        try { if (-not $process.HasExited) { $process.Kill() } } catch { }
    }
}
if ($timedOut) {
    $null = $process.WaitForExit(5000)
    $stdOutText = ''; $stdErrText = ''
    if ($stdoutTask.Wait(5000)) { $stdOutText = $stdoutTask.Result }
    if ($stderrTask.Wait(1000)) { $stdErrText = $stderrTask.Result }
    $exitCode = 124
} else {
    $process.WaitForExit()
    $stdOutText = $stdoutTask.Result
    $stdErrText = $stderrTask.Result
    $exitCode = $process.ExitCode
}

$result = [pscustomobject]@{
    ExitCode    = $exitCode
    StdOut      = $stdOutText
    StdErr      = $stdErrText
    CommandLine = $commandLine.TrimEnd()
    TimedOut    = $timedOut
}

if ($PassThru) {
    $result
} else {
    if ($result.StdOut) { Write-Output ($result.StdOut -replace '\r?\n$', '') }
    if ($result.StdErr) { [Console]::Error.Write($result.StdErr) }
    if ($timedOut) { [Console]::Error.WriteLine("Invoke-Native: timed out after $TimeoutSeconds s; process killed.") }
}
exit $exitCode
