<#
.SYNOPSIS
Finds file names and paths that break on Windows: reserved names (CON, NUL, AUX, COM1, LPT1...),
forbidden characters, trailing dots or spaces, names that differ only by case, and paths that are too long.
Read-only; runs on any OS, so you can check a repository before Windows users clone it.

.DESCRIPTION
Give it names directly (-Name), a folder to walk (-Path), or a git repository (-GitRepo, which reads
`git ls-files`, so it also sees names that could not be checked out on this machine).
-BaseLength is the length of the folder the repository will live in on a user's machine; the default
of 60 matches something like C:\Users\someone\source\repos\project\. Findings are objects with Path, Rule
and Detail. -FailOnFinding makes the exit code 1 when anything is found.

.EXAMPLE
& .\Test-PathName.ps1 -GitRepo .

.EXAMPLE
& .\Test-PathName.ps1 -Name 'docs/aux.md', 'src/a:b.ts', 'README.md', 'readme.md'

.EXAMPLE
& .\Test-PathName.ps1 -Path .\fixtures -BaseLength 100 -FailOnFinding
#>
[CmdletBinding(DefaultParameterSetName = 'Name')]
param(
    [Parameter(ParameterSetName = 'Name', Mandatory = $true, Position = 0)][string[]]$Name,
    [Parameter(ParameterSetName = 'Path', Mandatory = $true)][string]$Path,
    [Parameter(ParameterSetName = 'Git', Mandatory = $true)][string]$GitRepo,
    [int]$BaseLength = 60,
    [int]$MaxPath = 259,
    [switch]$FailOnFinding
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

$reserved = @('CON', 'PRN', 'AUX', 'NUL', 'CONIN$', 'CONOUT$') + (1..9 | ForEach-Object { "COM$_" }) + (1..9 | ForEach-Object { "LPT$_" })
$badChars = [char[]]'<>:"|?*\'

function Get-Names {
    if ($PSCmdlet.ParameterSetName -eq 'Name') { return @($Name | ForEach-Object { $_.Replace([string][char]92, '/') }) }   # also accept backslash paths
    if ($PSCmdlet.ParameterSetName -eq 'Git') {
        $root = (Resolve-Path -LiteralPath $GitRepo).ProviderPath
        # Read git's UTF-8 output directly; the console code page would garble non-ASCII names.
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = (Get-Command git -CommandType Application | Select-Object -First 1).Source
        $psi.Arguments = 'ls-files -z'
        $psi.WorkingDirectory = $root
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $psi.StandardOutputEncoding = New-Object System.Text.UTF8Encoding $false
        $proc = [Diagnostics.Process]::Start($psi)
        $errTask = $proc.StandardError.ReadToEndAsync()
        $raw = $proc.StandardOutput.ReadToEnd()
        $proc.WaitForExit()
        if ($proc.ExitCode -ne 0) { throw "git ls-files failed in ${root}: $($errTask.Result)" }
        return @($raw.Split([char]0) | Where-Object { $_ -ne '' })
    }
    $root = (Resolve-Path -LiteralPath $Path).ProviderPath
    $list = New-Object System.Collections.Generic.List[string]
    foreach ($f in [IO.Directory]::EnumerateFileSystemEntries($root, '*', [IO.SearchOption]::AllDirectories)) {
        $rel = $f.Substring($root.Length).TrimStart('\', '/')
        if ($rel -match '(^|[\\/])\.git([\\/]|$)') { continue }
        $list.Add(($rel -replace '\\', '/'))
    }
    return $list
}

$findings = New-Object System.Collections.Generic.List[object]
$spellings = @{}
$names = @(Get-Names)
foreach ($n in $names) {
    $components = $n.Split('/')
    foreach ($c in $components) {
        if ($c -eq '') { continue }
        $stem = $c.Split('.')[0].TrimEnd(' ')
        if ($reserved -contains $stem.ToUpperInvariant()) {
            $findings.Add([pscustomobject]@{ Path = $n; Rule = 'reserved-name'; Detail = "'$c' is a reserved device name on Windows (any extension)" })
        }
        $bad = @($c.ToCharArray() | Where-Object { ($badChars -contains $_) -or ([int]$_ -lt 32) } | Select-Object -Unique)
        if ($bad.Count -gt 0) {
            $shown = ($bad | ForEach-Object { if ([int]$_ -lt 32) { '0x{0:X2}' -f [int]$_ } else { [string]$_ } }) -join ' '
            $findings.Add([pscustomobject]@{ Path = $n; Rule = 'invalid-char'; Detail = "'$c' contains characters Windows forbids: $shown" })
        }
        if ($c.EndsWith('.') -or $c.EndsWith(' ')) {
            $findings.Add([pscustomobject]@{ Path = $n; Rule = 'trailing-dot-or-space'; Detail = "'$c' ends with a dot or space; Windows strips it" })
        }
        if ($c.Length -gt 255) {
            $findings.Add([pscustomobject]@{ Path = $n; Rule = 'name-too-long'; Detail = "component is $($c.Length) characters (max 255)" })
        }
    }
    $total = $BaseLength + $n.Length
    if ($total -gt $MaxPath) {
        $findings.Add([pscustomobject]@{ Path = $n; Rule = 'path-too-long'; Detail = "$total characters with a $BaseLength-character base folder (limit $MaxPath without long-path support; git needs core.longpaths=true)" })
    }
    # Case-only collisions, checked for the path and every parent folder.
    $acc = ''
    foreach ($c in $components) {
        if ($acc) { $acc = "$acc/$c" } else { $acc = $c }
        $key = $acc.ToLowerInvariant()
        if (-not $spellings.ContainsKey($key)) {
            $spellings[$key] = New-Object System.Collections.Generic.List[string]
            $spellings[$key].Add($acc)
        } elseif (-not $spellings[$key].Contains($acc)) {
            $first = $spellings[$key][0]
            $findings.Add([pscustomobject]@{ Path = $acc; Rule = 'case-collision'; Detail = "differs only by case from '$first'; on Windows both map to one file or folder" })
            $spellings[$key].Add($acc)
        }
    }
}

# Duplicate input names would repeat findings; keep each once.
$unique = New-Object System.Collections.Generic.List[object]
$keys = @{}
foreach ($f in $findings) {
    $k = "$($f.Rule)|$($f.Path)|$($f.Detail)"
    if (-not $keys.ContainsKey($k)) { $keys[$k] = $true; $unique.Add($f) }
}
$unique
if ($FailOnFinding -and $unique.Count -gt 0) { exit 1 }
exit 0
