# Runs every fenced code block in the skills' Markdown files on Windows.
# ```powershell blocks run in a fresh child of the current PowerShell (5.1 or 7) with
# $ErrorActionPreference = 'Stop'; ```json blocks must parse. Add "no-run" after the language
# name for blocks that are templates, need placeholders, install software or change settings.
# ASCII only.

function Get-CodeBlocks {
    param([string]$File)
    $lines = [IO.File]::ReadAllLines($File)
    $blocks = New-Object System.Collections.Generic.List[object]
    $inBlock = $false
    $info = ''
    $start = 0
    $buf = New-Object System.Collections.Generic.List[string]
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $line = $lines[$i]
        $trim = $line.TrimStart()
        if (-not $inBlock -and $trim.StartsWith('```')) {
            $inBlock = $true
            $info = $trim.Substring(3).Trim()
            $start = $i + 1
            $indent = $line.Length - $trim.Length
            $buf.Clear()
            continue
        }
        if ($inBlock -and $trim -eq '```') {
            $inBlock = $false
            $blocks.Add([pscustomobject]@{ File = $File; Line = $start; Info = $info; Code = ($buf -join "`n") })
            continue
        }
        if ($inBlock) {
            if ($line.Length -ge $indent -and $line.Substring(0, $indent).Trim() -eq '') { $buf.Add($line.Substring($indent)) } else { $buf.Add($line) }
        }
    }
    return $blocks
}

$mdFiles = @(Get-ChildItem -LiteralPath $script:SkillsRoot -Recurse -Filter '*.md' | Sort-Object FullName)
$allBlocks = @($mdFiles | ForEach-Object { Get-CodeBlocks $_.FullName })

Test 'skills contain runnable PowerShell snippets' {
    $runnable = @($allBlocks | Where-Object { $_.Info -eq 'powershell' })
    Assert-True ($runnable.Count -ge 10) "only $($runnable.Count) runnable snippets"
}

foreach ($b in $allBlocks) {
    $block = $b
    $rel = $block.File.Substring($script:SkillsRoot.Length + 1) -replace '\\', '/'
    $parts = @($block.Info -split '\s+' | Where-Object { $_ })
    $lang = ''
    if ($parts.Count -gt 0) { $lang = $parts[0].ToLowerInvariant() }
    $noRun = $parts -contains 'no-run'
    if ($lang -eq 'json') {
        Test "snippet $($rel):$($block.Line) (json parses)" {
            $null = $block.Code | ConvertFrom-Json
        }
        continue
    }
    if ($lang -ne 'powershell' -and $lang -ne 'bash' -and $lang -ne 'cmd') { continue }
    Test "snippet $($rel):$($block.Line) ($lang)" -WindowsOnly {
        if ($noRun) { Skip-Test 'marked no-run (template, placeholder or side effect)' }
        $dir = New-TestDir 'snip'
        # <this-skill> in the docs means "the folder that holds this SKILL.md".
        $skillDir = Split-Path -Parent $block.File
        if ((Split-Path -Leaf $skillDir) -eq 'references') { $skillDir = Split-Path -Parent $skillDir }
        $code = $block.Code.Replace('<this-skill>', $skillDir)
        if ($lang -eq 'powershell') {
            $r = Invoke-Child -Code ("`$ErrorActionPreference = 'Stop'`n" + $code) -WorkingDirectory $dir -NoUtf8Prelude
            Assert-Equal 0 $r.ExitCode "exit code; stderr: $($r.StdErr.Trim())"
            Assert-Equal '' $r.StdErr.Trim() 'stderr should be empty'
        } elseif ($lang -eq 'bash') {
            $bash = Get-GitBash
            if (-not $bash) { Skip-Test 'needs Git Bash' }
            $f = Join-Path $dir 'snippet.sh'
            Write-Utf8File $f ($block.Code + "`n")
            $r = Invoke-Process -FilePath $bash -ArgumentList @(($f -replace '\\', '/')) -WorkingDirectory $dir
            Assert-Equal 0 $r.ExitCode "exit code; stderr: $($r.StdErr.Trim())"
        } else {
            $f = Join-Path $dir 'snippet.cmd'
            [IO.File]::WriteAllText($f, "@echo off`r`n" + ($block.Code -replace "`n", "`r`n") + "`r`n")
            $r = Invoke-Process -FilePath $env:ComSpec -RawArguments ('/d /c "' + $f + '"') -WorkingDirectory $dir
            Assert-Equal 0 $r.ExitCode "exit code; stderr: $($r.StdErr.Trim())"
        }
    }
}
