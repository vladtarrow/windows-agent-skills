# Structure checks: skill frontmatter, sizes, links, scripts, plugin manifests, privacy. ASCII only.

function Get-Frontmatter {
    # Minimal YAML frontmatter reader for "key: value" lines with optional double-quoted values.
    param([string]$File)
    $lines = [IO.File]::ReadAllLines($File)
    if ($lines.Count -lt 3 -or $lines[0] -ne '---') { throw "$File does not start with --- on line 1" }
    $end = -1
    for ($i = 1; $i -lt $lines.Count; $i++) { if ($lines[$i] -eq '---') { $end = $i; break } }
    if ($end -lt 0) { throw "$File has no closing ---" }
    $data = [ordered]@{}
    for ($i = 1; $i -lt $end; $i++) {
        $m = [regex]::Match($lines[$i], '^([A-Za-z][\w-]*):\s*(.*)$')
        if (-not $m.Success) { throw "$File frontmatter line $($i + 1) is not key: value" }
        $v = $m.Groups[2].Value
        if ($v.StartsWith('"')) {
            if (-not $v.EndsWith('"') -or $v.Length -lt 2) { throw "$File $($m.Groups[1].Value): unterminated string" }
            $inner = $v.Substring(1, $v.Length - 2)
            if ([regex]::IsMatch($inner, '(?<!\\)"')) { throw "$File $($m.Groups[1].Value): unescaped double quote" }
            $v = [regex]::Replace($inner, '\\(.)', '$1')
        }
        $data[$m.Groups[1].Value] = $v
    }
    return $data
}

$skillDirs = @(Get-ChildItem -LiteralPath $script:SkillsRoot -Directory | Sort-Object Name)
$expectedSkills = @('port-to-windows', 'windows-dev-setup', 'windows-encoding', 'windows-paths-files', 'windows-shell', 'windows-system-readonly')

Test 'the pack has exactly the six documented skills' {
    Assert-Equal ($expectedSkills -join ',') (($skillDirs | ForEach-Object { $_.Name }) -join ',')
}

foreach ($sd in $skillDirs) {
    $dir = $sd
    Test "skill $($dir.Name): frontmatter, size and layout" {
        $skillMd = Join-Path $dir.FullName 'SKILL.md'
        Assert-True (Test-Path -LiteralPath $skillMd) 'SKILL.md exists'
        $fm = Get-Frontmatter $skillMd
        $keys = @($fm.Keys)
        Assert-Equal 'name' $keys[0] 'first key'
        Assert-Equal 'description' $keys[1] 'second key'
        Assert-Equal $dir.Name $fm['name'] 'name must match the folder'
        Assert-Match '^[a-z0-9]+(-[a-z0-9]+)*$' $fm['name'] 'name format'
        Assert-True ($fm['name'].Length -le 64) 'name length'
        $desc = $fm['description']
        Assert-True ($desc.Length -ge 100 -and $desc.Length -le 1024) "description length $($desc.Length) (agentskills.io allows 1-1024)"
        Assert-Match '^Use when' $desc 'description starts with the use case'
        $lineCount = [IO.File]::ReadAllLines($skillMd).Count
        Assert-True ($lineCount -lt 500) "SKILL.md has $lineCount lines"
        Assert-True (Test-Path -LiteralPath (Join-Path (Join-Path $dir.FullName 'references') 'gotchas.md')) 'references/gotchas.md exists'
        $text = [IO.File]::ReadAllText($skillMd)
        Assert-NotMatch '\$\{CLAUDE_' $text 'no agent-specific variables in a cross-agent skill'
        $scriptsDir = Join-Path $dir.FullName 'scripts'
        if (Test-Path -LiteralPath $scriptsDir) {
            foreach ($s in (Get-ChildItem -LiteralPath $scriptsDir -Filter '*.ps1')) {
                Assert-Match ([regex]::Escape("scripts/$($s.Name)")) $text "SKILL.md must document scripts/$($s.Name)"
            }
        }
    }
}

Test 'every PowerShell file is ASCII and parses without errors' {
    $files = @(Get-ChildItem -LiteralPath $script:RepoRoot -Recurse -Filter '*.ps1' | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' })
    Assert-True ($files.Count -ge 20) "only $($files.Count) .ps1 files"
    foreach ($f in $files) {
        $bytes = [IO.File]::ReadAllBytes($f.FullName)
        $nonAscii = @($bytes | Where-Object { $_ -ge 0x80 }).Count
        Assert-Equal 0 $nonAscii "$($f.Name) has non-ASCII bytes (Windows PowerShell 5.1 would read them as ANSI)"
        $tokens = $null; $errors = $null
        $null = [System.Management.Automation.Language.Parser]::ParseFile($f.FullName, [ref]$tokens, [ref]$errors)
        Assert-Equal 0 @($errors).Count "$($f.Name) parse errors: $(@($errors) | ForEach-Object { $_.Message })"
    }
}

Test 'every helper script has help text and is exercised by a test file' {
    $tests = (Get-ChildItem -LiteralPath $PSScriptRoot -Filter '*.Tests.ps1' | ForEach-Object { [IO.File]::ReadAllText($_.FullName) }) -join "`n"
    foreach ($s in (Get-ChildItem -LiteralPath $script:SkillsRoot -Recurse -Filter '*.ps1')) {
        $t = [IO.File]::ReadAllText($s.FullName)
        Assert-Match '\.SYNOPSIS' $t "$($s.Name) needs comment-based help"
        Assert-Match ([regex]::Escape("'$($s.Name)'")) $tests "$($s.Name) is not referenced by any test"
    }
}

Test 'relative links in Markdown files resolve' {
    $md = @(Get-ChildItem -LiteralPath $script:RepoRoot -Recurse -Filter '*.md' | Where-Object { $_.FullName -notmatch '[\\/](\.git|fixtures)[\\/]' })
    foreach ($f in $md) {
        $text = [IO.File]::ReadAllText($f.FullName)
        $noCode = [regex]::Replace($text, '(?s)```.*?```', '')
        $noCode = [regex]::Replace($noCode, '`[^`]*`', '')
        foreach ($m in [regex]::Matches($noCode, '\]\(([^)\s]+)\)')) {
            $target = $m.Groups[1].Value
            if ($target -match '^(https?:|mailto:|#)') { continue }
            $target = ($target -split '#')[0]
            if (-not $target) { continue }
            $full = Join-Path (Split-Path -Parent $f.FullName) ([Uri]::UnescapeDataString($target))
            Assert-True (Test-Path -LiteralPath $full) "$($f.Name): broken link $target"
        }
    }
}

Test 'plugin and marketplace manifests are valid' {
    $pluginPath = Join-Path (Join-Path $script:RepoRoot '.claude-plugin') 'plugin.json'
    $marketPath = Join-Path (Join-Path $script:RepoRoot '.claude-plugin') 'marketplace.json'
    $plugin = [IO.File]::ReadAllText($pluginPath) | ConvertFrom-Json
    $market = [IO.File]::ReadAllText($marketPath) | ConvertFrom-Json
    Assert-Equal 'windows-agent-skills' $plugin.name
    Assert-Match '^\d+\.\d+\.\d+$' $plugin.version
    Assert-Equal 'MIT' $plugin.license
    Assert-True ([bool]$plugin.author.name) 'author.name'
    Assert-True (@($plugin.keywords).Count -ge 5) 'keywords'
    Assert-Match '^[A-Za-z0-9][A-Za-z0-9._-]*$' $market.name 'marketplace name characters'
    Assert-True ($market.name -notin @('agent-skills', 'claude-code-marketplace', 'claude-code-plugins', 'claude-plugins-official', 'anthropic-marketplace', 'anthropic-plugins')) 'reserved marketplace name'
    Assert-True ([bool]$market.owner.name) 'owner.name'
    $entry = @($market.plugins)[0]
    Assert-Equal $plugin.name $entry.name 'marketplace entry name must equal plugin name'
    Assert-Equal './' $entry.source
    Assert-Equal $plugin.version $entry.version 'versions in sync'
    Assert-NotMatch '(?i)(claude|anthropic|openai|codex|gemini|copilot|cursor)' $plugin.name 'no vendor names in the plugin name'
}

Test 'no personal data from this machine in tracked files' {
    $needles = @(@([Environment]::UserName, [Environment]::MachineName) | Where-Object { $_ -and $_.Length -ge 5 -and $_ -notin @('runner', 'runneradmin') })
    if ($needles.Count -eq 0) { Skip-Test 'nothing specific to look for on this machine' }
    $files = @(Get-ChildItem -LiteralPath $script:RepoRoot -Recurse -File | Where-Object { $_.FullName -notmatch '[\\/]\.git[\\/]' })
    foreach ($f in $files) {
        $text = [IO.File]::ReadAllText($f.FullName)
        foreach ($n in $needles) {
            Assert-True ($text.IndexOf($n, [StringComparison]::OrdinalIgnoreCase) -lt 0) "$($f.Name) contains a local user or machine name"
        }
    }
}

Test 'tools/New-TerminalSvg.ps1 renders well-formed SVG and keeps the text' {
    $d = New-TestDir 'svg'
    $in = Join-Path $d 'in.txt'
    Write-Utf8File $in "PASS  ok <tag> & more`nWARN  second`n      fix: do this`nSummary: 1 PASS`n"
    $out = Join-Path $d 'out.svg'
    $null = & (Join-Path (Join-Path $script:RepoRoot 'tools') 'New-TerminalSvg.ps1') -InputFile $in -OutputFile $out -Title 'demo' -Command 'cmd /c ver'
    [xml]$svg = [IO.File]::ReadAllText($out)
    Assert-Equal 'svg' $svg.DocumentElement.LocalName
    $plain = ($svg.DocumentElement.InnerText).Replace([string][char]0xA0, ' ')
    Assert-Match 'ok <tag> & more' $plain
    Assert-Match 'PS> cmd /c ver' $plain
}

Test 'README files exist in seven languages with a language switcher on line 1' {
    $langs = @('README.md', 'README.zh-CN.md', 'README.es.md', 'README.de.md', 'README.fr.md', 'README.it.md', 'README.pt-BR.md')
    $english = Join-Path $script:RepoRoot 'README.md'
    if (-not (Test-Path -LiteralPath $english)) { Skip-Test 'README not written yet' }
    $enBlocks = [regex]::Matches([IO.File]::ReadAllText($english), '(?ms)^```.*?^```') | ForEach-Object { $_.Value }
    foreach ($l in $langs) {
        $p = Join-Path $script:RepoRoot $l
        Assert-True (Test-Path -LiteralPath $p) "$l exists"
        $first = [IO.File]::ReadAllLines($p)[0]
        foreach ($other in $langs) { if ($other -ne $l) { Assert-Match ([regex]::Escape("($other)")) $first "$l line 1 links $other" } }
        Assert-Match '^\*\*[^*]+\*\*|\| \*\*[^*]+\*\*' $first "$l marks its own language in bold"
        $blocks = [regex]::Matches([IO.File]::ReadAllText($p), '(?ms)^```.*?^```') | ForEach-Object { $_.Value }
        Assert-Equal (@($enBlocks).Count) (@($blocks).Count) "$l code block count"
        for ($i = 0; $i -lt @($enBlocks).Count; $i++) { Assert-True (@($enBlocks)[$i] -ceq @($blocks)[$i]) "$l code block $($i + 1) differs from English" }
    }
}
