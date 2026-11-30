<#
.SYNOPSIS
Deletes files or folder trees the way Windows needs: clears read-only flags, never follows junctions or
symlinks, handles paths longer than 260 characters, retries short-lived locks, and names the process
that holds a file when the delete still fails.

.DESCRIPTION
Only delete what the user asked you to delete. Supports -WhatIf.

- Junctions and symbolic links are removed as links. Their targets are never touched.
- Read-only, hidden and system attributes are cleared before deleting (git object files are read-only).
- Paths are passed to .NET with the \\?\ prefix, so deep trees such as node_modules delete even when
  long paths are not enabled.
- Sharing violations (antivirus, indexer, a watcher that just closed) are retried with a growing delay.
- If a file is still locked, Find-FileLock.ps1 (same folder) reports which process holds it.
- Refuses drive roots; anything inside or above the Windows, Program Files and ProgramData folders;
  the user profile, AppData and any folder above them (C:\Users); and the current location or any
  folder above it. 8.3 aliases (C:\PROGRA~1) are expanded first.

Exit code 0 when everything was deleted, 1 otherwise.

.EXAMPLE
& .\Remove-PathSafe.ps1 -Path .\node_modules -WhatIf

.EXAMPLE
& .\Remove-PathSafe.ps1 -Path .\dist, .\.venv
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true, Position = 0)][string[]]$Path,
    [int]$Retries = 6,
    [int]$InitialDelayMs = 100
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'
$onWindows = [Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT

function ConvertTo-ExtendedPath {
    param([string]$FullPath)
    if (-not $onWindows) { return $FullPath }
    if ($FullPath.StartsWith('\\?\')) { return $FullPath }
    if ($FullPath.StartsWith('\\')) { return '\\?\UNC\' + $FullPath.Substring(2) }
    return '\\?\' + $FullPath
}

function Invoke-WithRetry {
    param([scriptblock]$Action, [string]$What)
    $delay = $InitialDelayMs
    for ($attempt = 0; ; $attempt++) {
        try { & $Action; return $true } catch {
            $ex = $_.Exception
            while ($ex.InnerException -and -not ($ex -is [IO.IOException] -or $ex -is [UnauthorizedAccessException])) { $ex = $ex.InnerException }
            if ($ex -is [IO.DirectoryNotFoundException] -or $ex -is [IO.FileNotFoundException]) { return $true }
            if ($attempt -ge $Retries) {
                $script:failures.Add([pscustomobject]@{ Path = $What; Error = $ex.Message })
                return $false
            }
            Start-Sleep -Milliseconds $delay
            $delay = [Math]::Min($delay * 2, 3000)
        }
    }
}

function Remove-Tree {
    param([string]$FullPath)
    $ext = ConvertTo-ExtendedPath $FullPath
    $info = New-Object IO.DirectoryInfo $ext
    if (($info.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0) {
        # Junction or directory symlink: remove the link only.
        if (Invoke-WithRetry { [IO.Directory]::Delete($ext, $false) } $FullPath) { $script:links++ }
        return
    }
    foreach ($entry in $info.EnumerateFileSystemInfos()) {
        $childFull = Join-Path $FullPath $entry.Name
        $childExt = ConvertTo-ExtendedPath $childFull
        if ($entry -is [IO.DirectoryInfo]) {
            Remove-Tree $childFull
            continue
        }
        if (($entry.Attributes -band ([IO.FileAttributes]::ReadOnly -bor [IO.FileAttributes]::Hidden -bor [IO.FileAttributes]::System)) -ne 0) {
            try { [IO.File]::SetAttributes($childExt, [IO.FileAttributes]::Normal) } catch { }
        }
        $isLink = ($entry.Attributes -band [IO.FileAttributes]::ReparsePoint) -ne 0
        if (Invoke-WithRetry { [IO.File]::Delete($childExt) } $childFull) {
            if ($isLink) { $script:links++ } else { $script:files++ }
        }
    }
    if (($info.Attributes -band [IO.FileAttributes]::ReadOnly) -ne 0) {
        try { $info.Attributes = [IO.FileAttributes]::Directory } catch { }
    }
    if (Invoke-WithRetry { [IO.Directory]::Delete($ext, $false) } $FullPath) { $script:dirs++ }
}

function Test-Protected {
    param([string]$FullPath)
    $norm = $FullPath.TrimEnd('\', '/')
    if ($norm -match '^[A-Za-z]:$' -or $norm -eq '' -or $norm -eq '/') { return 'a drive root' }
    # Expand 8.3 aliases such as C:\PROGRA~1 before comparing.
    try { $norm = (Get-Item -LiteralPath $FullPath -Force -ErrorAction Stop).FullName.TrimEnd('\', '/') } catch { }
    $sep = [IO.Path]::DirectorySeparatorChar
    $isUnder = { param($child, $parent) $child.Equals($parent, [StringComparison]::OrdinalIgnoreCase) -or $child.StartsWith($parent + $sep, [StringComparison]::OrdinalIgnoreCase) }
    $long = { param($p) try { (Get-Item -LiteralPath $p -Force -ErrorAction Stop).FullName.TrimEnd('\', '/') } catch { $p.TrimEnd('\', '/') } }
    # Never delete these, anything inside the system ones, or any folder that contains one of them.
    $system = @($env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}, $env:ProgramW6432, $env:ProgramData) | Where-Object { $_ } | ForEach-Object { & $long $_ }
    $keep = @($env:USERPROFILE, $HOME, $env:APPDATA, $env:LOCALAPPDATA) | Where-Object { $_ } | ForEach-Object { & $long $_ }
    if ($sep -eq '/') { $system += @('/bin', '/boot', '/dev', '/etc', '/lib', '/lib64', '/opt', '/proc', '/sbin', '/sys', '/usr', '/var', '/System', '/Library', '/Applications') }
    if ($env:USERPROFILE) { $keep += (Split-Path -Parent (& $long $env:USERPROFILE)) }   # C:\Users
    if ($HOME -and $sep -eq '/') { $keep += (Split-Path -Parent $HOME) }                   # /home or /Users
    foreach ($s in $system) {
        if ((& $isUnder $norm $s) -or (& $isUnder $s $norm)) { return "a system folder or a folder that contains one ($s)" }
    }
    foreach ($k in $keep) {
        if (& $isUnder $k $norm) { return "a user profile folder or a folder that contains one ($k)" }
    }
    $here = (Get-Location).ProviderPath.TrimEnd('\', '/')
    if ($here.Equals($norm, [StringComparison]::OrdinalIgnoreCase) -or $here.StartsWith($norm + $sep, [StringComparison]::OrdinalIgnoreCase)) {
        return 'the current location or a folder above it (Set-Location elsewhere first)'
    }
    return $null
}

$script:failures = New-Object System.Collections.Generic.List[object]
$summary = New-Object System.Collections.Generic.List[object]
foreach ($p in $Path) {
    $script:files = 0; $script:dirs = 0; $script:links = 0
    $startFailures = $script:failures.Count
    # Not [IO.Path]::GetFullPath: on .NET Framework it turns a file named "nul" into the device \\.\nul.
    $full = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($p).TrimEnd('\', '/')
    if ($full -match '^[A-Za-z]:$') { $full += '\' }
    if ($full -eq '') { $full = [string][IO.Path]::DirectorySeparatorChar }
    $ext = ConvertTo-ExtendedPath $full
    $isDir = [IO.Directory]::Exists($ext)
    $isFile = (-not $isDir) -and [IO.File]::Exists($ext)
    if (-not $isDir -and -not $isFile) {
        $summary.Add([pscustomobject]@{ Path = $full; Deleted = $false; Files = 0; Folders = 0; Links = 0; Note = 'not found' })
        continue
    }
    $why = Test-Protected $full
    if ($why) {
        $script:failures.Add([pscustomobject]@{ Path = $full; Error = "refused: $why" })
        $summary.Add([pscustomobject]@{ Path = $full; Deleted = $false; Files = 0; Folders = 0; Links = 0; Note = "refused: $why" })
        continue
    }
    if (-not $PSCmdlet.ShouldProcess($full, 'Delete')) { continue }
    if ($isDir) {
        Remove-Tree $full
    } else {
        try { [IO.File]::SetAttributes($ext, [IO.FileAttributes]::Normal) } catch { }
        if (Invoke-WithRetry { [IO.File]::Delete($ext) } $full) { $script:files++ }
    }
    $ok = ($script:failures.Count -eq $startFailures) -and -not ([IO.Directory]::Exists($ext) -or [IO.File]::Exists($ext))
    $note = ''
    if (-not $ok) { $note = "$($script:failures.Count - $startFailures) item(s) failed" }
    $summary.Add([pscustomobject]@{ Path = $full; Deleted = $ok; Files = $script:files; Folders = $script:dirs; Links = $script:links; Note = $note })
}

$summary
if ($script:failures.Count -gt 0) {
    Write-Warning "$($script:failures.Count) item(s) could not be deleted:"
    $locked = New-Object System.Collections.Generic.List[string]
    foreach ($f in ($script:failures | Select-Object -First 20)) {
        Write-Warning "  $($f.Path): $($f.Error)"
        if ($onWindows -and $f.Error -notlike 'refused:*' -and [IO.File]::Exists((ConvertTo-ExtendedPath $f.Path))) { $locked.Add($f.Path) }
    }
    $finder = Join-Path $PSScriptRoot 'Find-FileLock.ps1'
    if ($locked.Count -gt 0 -and (Test-Path -LiteralPath $finder)) {
        # ForEach-Object unrolls the array; in 5.1 ConvertFrom-Json emits it as one object.
        $holders = @(& $finder -Path ($locked | Select-Object -First 20) -Json | ConvertFrom-Json | ForEach-Object { $_ })
        foreach ($h in $holders) {
            if ($h) { Write-Warning "  held by PID $($h.ProcessId) $($h.ProcessName) ($($h.Type)): $($h.Target)" }
        }
        if ($holders.Count -eq 0) { Write-Warning '  Restart Manager found no holder: a terminal or program may have its current directory inside, or the file is protected.' }
    }
    exit 1
}
exit 0
