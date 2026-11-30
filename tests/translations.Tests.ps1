# Runs every cell of skills/windows-shell/references/posix-to-powershell.md on Windows:
# bash cells in Git Bash, PowerShell cells in this PowerShell, cmd cells in cmd.exe.
# Notes markers: "Not tested:" skips a row, "Git Bash lacks" skips the bash cell,
# "Nonzero exit" allows a non-zero exit code.

$tableFile = Join-Path (Join-Path (Join-Path $script:SkillsRoot 'windows-shell') 'references') 'posix-to-powershell.md'

function Get-CellCode {
    param([string]$Cell)
    $c = $Cell.Trim()
    if ($c -eq '' -or $c -eq [string][char]0x2014) { return $null }
    $m = [regex]::Match($c, '^(`+)(.+?)\1$')
    if (-not $m.Success) { throw "cell is not a single code span: $c" }
    $code = $m.Groups[2].Value
    if ($code.Length -ge 2 -and $code.StartsWith(' ') -and $code.EndsWith(' ')) { $code = $code.Substring(1, $code.Length - 2) }
    return $code.Replace('\|', '|')
}

function Get-TranslationRows {
    $rows = New-Object System.Collections.Generic.List[object]
    foreach ($line in [IO.File]::ReadAllLines($tableFile)) {
        if (-not $line.StartsWith('|')) { continue }
        if ($line -match '^\|\s*Task\s*\|' -or $line -match '^\|---') { continue }
        $inner = $line.Trim()
        $inner = $inner.Substring(1, $inner.Length - 2)
        $cells = @([regex]::Split($inner, '(?<!\\)\|') | ForEach-Object { $_.Trim() })
        if ($cells.Count -ne 5) { throw "expected 5 cells, got $($cells.Count): $line" }
        $rows.Add([pscustomobject]@{
            Task = $cells[0]; Bash = (Get-CellCode $cells[1]); PowerShell = (Get-CellCode $cells[2]); Cmd = (Get-CellCode $cells[3]); Notes = $cells[4]
        })
    }
    return $rows
}

function New-TranslationSandbox {
    $d = New-TestDir 'tr'
    $lines = (1..10 | ForEach-Object { "line$_" }) -join "`n"
    Write-Utf8File (Join-Path $d 'a.txt') ($lines + "`n")
    Write-Utf8File (Join-Path $d 'b.txt') "line1`nline2`nLINE3`n"
    Write-Utf8File (Join-Path $d 'data.csv') "name,qty`napple,3`npear,5`napple,2`n"
    Write-Utf8File (Join-Path $d 'package.json') '{"name":"demo","version":"1.2.3"}'
    Write-Utf8File (Join-Path $d 'old.txt') "old`n"
    Write-Utf8File (Join-Path $d 'app.log') "log`n"
    Write-Utf8File (Join-Path $d 'x.log') "x`n"
    $null = New-Item -ItemType Directory (Join-Path $d 'src')
    Write-Utf8File (Join-Path (Join-Path $d 'src') 'main.txt') "TODO: fix`n"
    Write-Utf8File (Join-Path (Join-Path $d 'src') 'notes.md') "# notes`n"
    $null = New-Item -ItemType Directory (Join-Path $d 'dir')
    Write-Utf8File (Join-Path (Join-Path $d 'dir') 'x.txt') "x`n"
    return $d
}

function ConvertTo-NormalizedLines {
    param($Text)
    $all = (@($Text) -join "`n") -replace "`r`n", "`n"
    $lines = @($all -split "`n" | ForEach-Object { $_.TrimEnd() })
    while ($lines.Count -gt 0 -and $lines[$lines.Count - 1] -eq '') { $lines = @($lines[0..($lines.Count - 2)]) }
    return , $lines
}

$sameOutput = @('print a file', 'first lines', 'last lines', 'count lines', 'pick a column', 'sort, unique',
    'Base64 of a file', 'number range', 'file name', 'CPU count', 'SHA-256')

$gitBash = $null
if (Test-OnWindows) { $gitBash = Get-GitBash }
$hasNode = [bool](Get-Command node -CommandType Application -ErrorAction SilentlyContinue)

Test 'Git Bash is available, so bash cells really run' -WindowsOnly {
    if (-not $gitBash) { Skip-Test 'Git Bash not found: bash cells are not checked on this machine' }
    $res = Invoke-Process -FilePath $gitBash -ArgumentList @('-c', 'head -n 2 <<< "$(printf ''x\ny\nz'')"')
    Assert-Equal 0 $res.ExitCode $res.StdErr
    Assert-Equal "x`ny" ($res.StdOut.Trim() -replace "`r`n", "`n")
}

Test 'table parses: every row has 5 cells and a PowerShell cell' {
    $rows = Get-TranslationRows
    Assert-True ($rows.Count -ge 40) "only $($rows.Count) rows"
    foreach ($r in $rows) { Assert-True ($null -ne $r.PowerShell) "row '$($r.Task)' has no PowerShell cell" }
}

foreach ($row in (Get-TranslationRows)) {
    $r = $row
    Test "translation: $($r.Task)" -WindowsOnly {
        if ($r.Notes -match 'Not tested:') { Skip-Test ($r.Notes -replace '^.*Not tested:\s*', '') }
        if ((-not $hasNode) -and ("$($r.Bash)$($r.PowerShell)$($r.Cmd)" -match '\bnode\b')) { Skip-Test 'needs node' }
        $anyExit = $r.Notes -match 'Nonzero exit'

        # PowerShell, in this process
        $sandbox = New-TranslationSandbox
        Push-Location -LiteralPath $sandbox
        $savedEap = $ErrorActionPreference
        try {
            $ErrorActionPreference = 'Stop'
            $global:LASTEXITCODE = 0
            $psOut = @(& ([scriptblock]::Create($r.PowerShell)) | ForEach-Object { "$_" })
        } catch {
            throw "PowerShell cell failed: $($_.Exception.Message)"
        } finally {
            $ErrorActionPreference = $savedEap
            Pop-Location
        }
        Get-Job | Remove-Job -Force -ErrorAction SilentlyContinue

        # cmd.exe
        if ($r.Cmd) {
            $sandbox = New-TranslationSandbox
            $res = Invoke-Process -FilePath $env:ComSpec -RawArguments ('/d /s /c "' + $r.Cmd + '"') -WorkingDirectory $sandbox -Encoding ([Console]::OutputEncoding.WebName)
            if (-not $anyExit) { Assert-Equal 0 $res.ExitCode "cmd cell exit code (stderr: $($res.StdErr.Trim()))" }
        }

        # bash (Git Bash)
        if ($r.Bash -and $gitBash -and ($r.Notes -notmatch 'Git Bash lacks')) {
            $sandbox = New-TranslationSandbox
            $scriptDir = New-TestDir 'sh'
            $cell = Join-Path $scriptDir 'cell.sh'
            Write-Utf8File $cell ($r.Bash + "`n")
            $res = Invoke-Process -FilePath $gitBash -ArgumentList @(($cell -replace '\\', '/')) -WorkingDirectory $sandbox -Environment @{ MSYS_NO_PATHCONV = $null }
            if (-not $anyExit) { Assert-Equal 0 $res.ExitCode "bash cell exit code (stderr: $($res.StdErr.Trim()))" }
            if ($sameOutput -contains $r.Task) {
                $b = ConvertTo-NormalizedLines $res.StdOut
                $p = ConvertTo-NormalizedLines $psOut
                if ($r.Task -eq 'SHA-256') { $b = @(($b[0] -split '\s+')[0]); $p = @($p[0]) }
                Assert-Equal ($b -join '|') ($p -join '|') 'bash and PowerShell output differ'
            }
        }
    }
}
