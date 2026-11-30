# Minimal test helpers shared by tests/*.Tests.ps1. No Pester needed.
# Works on Windows PowerShell 5.1 and PowerShell 7, on Windows and Linux.

$script:RepoRoot = Split-Path -Parent $PSScriptRoot
$script:SkillsRoot = Join-Path $script:RepoRoot 'skills'
$script:Results = New-Object System.Collections.Generic.List[object]
$script:TempDirs = New-Object System.Collections.Generic.List[string]
$script:CurrentFile = ''
$script:NameFilter = '*'

function Test-OnWindows {
    return [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT
}

function Get-ScriptPath {
    param([Parameter(Mandatory = $true)][string]$Skill, [Parameter(Mandatory = $true)][string]$Name)
    return Join-Path (Join-Path (Join-Path $script:SkillsRoot $Skill) 'scripts') $Name
}

function Skip-Test {
    param([string]$Reason)
    throw "SKIP: $Reason"
}

function Test {
    param(
        [Parameter(Mandatory = $true, Position = 0)][string]$Name,
        [Parameter(Mandatory = $true, Position = 1)][scriptblock]$Body,
        [switch]$WindowsOnly
    )
    $fullName = "$($script:CurrentFile): $Name"
    if ($fullName -notlike $script:NameFilter -and $Name -notlike $script:NameFilter) { return }
    $sw = [Diagnostics.Stopwatch]::StartNew()
    $status = 'PASS'
    $message = ''
    if ($WindowsOnly -and -not (Test-OnWindows)) {
        $status = 'SKIP'
        $message = 'Windows only'
    } else {
        try {
            $global:LASTEXITCODE = 0
            $null = & $Body
        } catch {
            $text = $_.Exception.Message
            if ($text -like 'SKIP: *') {
                $status = 'SKIP'
                $message = $text.Substring(6)
            } else {
                $status = 'FAIL'
                $line = $_.InvocationInfo.ScriptLineNumber
                $message = "$text (line $line)"
            }
        }
    }
    $sw.Stop()
    $script:Results.Add([pscustomobject]@{ Name = $fullName; Status = $status; Message = $message; Seconds = $sw.Elapsed.TotalSeconds })
    $suffix = ''
    if ($message) { $suffix = " -- $message" }
    Write-Host ("[{0}] {1}{2}" -f $status, $fullName, $suffix)
}

function Assert-True {
    param($Condition, [string]$Message = 'expected condition to be true')
    if (-not $Condition) { throw $Message }
}

function Assert-Equal {
    param($Expected, $Actual, [string]$Message = '')
    if ($Expected -is [array] -or $Actual -is [array]) {
        $e = @($Expected) -join "`n"
        $a = @($Actual) -join "`n"
    } else {
        $e = "$Expected"
        $a = "$Actual"
    }
    if ($e -cne $a) {
        throw "$Message expected [$e] but got [$a]".Trim()
    }
}

function Assert-Match {
    param([string]$Pattern, $Actual, [string]$Message = '')
    $text = @($Actual) -join "`n"
    if ($text -notmatch $Pattern) { throw "$Message expected match for /$Pattern/ in [$text]".Trim() }
}

function Assert-NotMatch {
    param([string]$Pattern, $Actual, [string]$Message = '')
    $text = @($Actual) -join "`n"
    if ($text -match $Pattern) { throw "$Message did not expect /$Pattern/ in [$text]".Trim() }
}

function Assert-Throws {
    param([scriptblock]$Body, [string]$Pattern = '.')
    $threw = $false
    try { & $Body } catch {
        $threw = $true
        if ($_.Exception.Message -notmatch $Pattern) { throw "exception [$($_.Exception.Message)] does not match /$Pattern/" }
    }
    if (-not $threw) { throw 'expected an exception' }
}

function New-TestDir {
    param([string]$Prefix = 't')
    $base = Join-Path ([IO.Path]::GetTempPath()) 'was-tests'
    $dir = Join-Path $base ($Prefix + '-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    $null = New-Item -ItemType Directory -Force -Path $dir
    $script:TempDirs.Add($dir)
    # Return the long form; on Windows %TEMP% often contains 8.3 names such as RUNNER~1.
    return (Get-Item -LiteralPath $dir).FullName
}

function Write-Utf8File {
    param([Parameter(Mandatory = $true)][string]$Path, [AllowEmptyString()][string]$Text, [switch]$Bom)
    $enc = New-Object System.Text.UTF8Encoding ([bool]$Bom)
    [IO.File]::WriteAllText($Path, $Text, $enc)
}

function Get-PowerShellExe {
    # Path of the PowerShell executable running the tests (powershell.exe or pwsh).
    return (Get-Process -Id $PID).Path
}

function Invoke-Child {
    # Runs PowerShell code in a fresh child process of the given executable and captures UTF-8 output.
    param(
        [Parameter(Mandatory = $true)][string]$Code,
        [string]$Exe = (Get-PowerShellExe),
        [string]$WorkingDirectory = (Get-Location).ProviderPath,
        [hashtable]$Environment = @{},
        [switch]$NoUtf8Prelude
    )
    $prelude = '$ProgressPreference = ''SilentlyContinue''; '
    if (-not $NoUtf8Prelude) {
        $prelude += '[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false; $OutputEncoding = [Console]::OutputEncoding; '
    }
    $encoded = [Convert]::ToBase64String([Text.Encoding]::Unicode.GetBytes($prelude + $Code))
    $childArgs = @('-NoProfile', '-NonInteractive')
    if (Test-OnWindows) { $childArgs += @('-ExecutionPolicy', 'Bypass') }
    $childArgs += @('-EncodedCommand', $encoded)
    return Invoke-Process -FilePath $Exe -ArgumentList $childArgs -WorkingDirectory $WorkingDirectory -Environment $Environment
}

function Invoke-Process {
    # Runs a program with an argument list (quoted for the Windows C runtime) and captures output.
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$ArgumentList = @(),
        # Use this exact command-line tail instead of quoting ArgumentList (needed for cmd /s /c).
        [string]$RawArguments = $null,
        [string]$WorkingDirectory = (Get-Location).ProviderPath,
        [hashtable]$Environment = @{},
        [string]$Encoding = 'utf-8',
        [string]$InputText = $null
    )
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $FilePath
    if ($RawArguments) {
        $psi.Arguments = $RawArguments
    } else {
        $psi.Arguments = (($ArgumentList | ForEach-Object { ConvertTo-TestArgument $_ }) -join ' ')
    }
    $psi.WorkingDirectory = $WorkingDirectory
    $psi.UseShellExecute = $false
    $psi.CreateNoWindow = $true
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.RedirectStandardInput = $true
    $enc = [Text.Encoding]::GetEncoding($Encoding)
    $psi.StandardOutputEncoding = $enc
    $psi.StandardErrorEncoding = $enc
    foreach ($k in $Environment.Keys) {
        if ($null -eq $Environment[$k]) { [void]$psi.EnvironmentVariables.Remove($k) } else { $psi.EnvironmentVariables[$k] = [string]$Environment[$k] }
    }
    # Windows PowerShell 5.1 (.NET Framework) would write a UTF-8 BOM into stdin when the console
    # input code page is 65001; use a BOM-less encoding while starting the process.
    $savedIn = $null
    if ($PSVersionTable.PSEdition -eq 'Desktop') {
        try {
            if ([Console]::InputEncoding.GetPreamble().Length -gt 0) {
                $savedIn = [Console]::InputEncoding
                [Console]::InputEncoding = New-Object System.Text.UTF8Encoding $false
            }
        } catch { $savedIn = $null }
    }
    try { $p = [Diagnostics.Process]::Start($psi) } finally { if ($savedIn) { try { [Console]::InputEncoding = $savedIn } catch { } } }
    $out = $p.StandardOutput.ReadToEndAsync()
    $err = $p.StandardError.ReadToEndAsync()
    if ($InputText) { $p.StandardInput.Write($InputText) }
    $p.StandardInput.Close()
    $p.WaitForExit()
    return [pscustomobject]@{ ExitCode = $p.ExitCode; StdOut = $out.Result; StdErr = $err.Result }
}

function ConvertTo-TestArgument {
    param([AllowEmptyString()][string]$Value)
    if ($Value.Length -gt 0 -and $Value -notmatch '[\s"]') { return $Value }
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.Append('"')
    $slashes = 0
    foreach ($ch in $Value.ToCharArray()) {
        if ($ch -eq '\') { $slashes++; continue }
        if ($ch -eq '"') { [void]$sb.Append('\', (2 * $slashes) + 1); [void]$sb.Append('"'); $slashes = 0; continue }
        if ($slashes -gt 0) { [void]$sb.Append('\', $slashes); $slashes = 0 }
        [void]$sb.Append($ch)
    }
    if ($slashes -gt 0) { [void]$sb.Append('\', 2 * $slashes) }
    [void]$sb.Append('"')
    return $sb.ToString()
}

function Get-GitBash {
    # Git Bash on Windows, plain bash elsewhere. Returns $null when not found.
    if (-not (Test-OnWindows)) {
        $b = Get-Command bash -ErrorAction SilentlyContinue
        if ($b) { return $b.Source }
        return $null
    }
    $candidates = @()
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if ($git) {
        $gitRoot = Split-Path -Parent (Split-Path -Parent $git.Source)
        $candidates += (Join-Path $gitRoot 'bin\bash.exe')
        $candidates += (Join-Path (Split-Path -Parent $gitRoot) 'bin\bash.exe')
    }
    $candidates += 'C:\Program Files\Git\bin\bash.exe'
    foreach ($c in $candidates) { if (Test-Path -LiteralPath $c) { return $c } }
    return $null
}

function Remove-TestDirs {
    foreach ($d in $script:TempDirs) {
        if (Test-Path -LiteralPath $d) {
            try { Remove-Item -LiteralPath $d -Recurse -Force -ErrorAction Stop } catch { Write-Host "note: could not remove $d ($($_.Exception.Message))" }
        }
    }
}
