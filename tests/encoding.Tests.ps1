# Tests for skills/windows-encoding. ASCII only: non-ASCII text is built from [char] codes.

$getEnc = Get-ScriptPath 'windows-encoding' 'Get-FileEncoding.ps1'
$convert = Get-ScriptPath 'windows-encoding' 'Convert-ToUtf8.ps1'
$enable = Get-ScriptPath 'windows-encoding' 'Enable-Utf8Session.ps1'
$report = Get-ScriptPath 'windows-encoding' 'Get-EncodingReport.ps1'

$privet = -join ([char[]](0x41F, 0x440, 0x438, 0x432, 0x435, 0x442))   # Cyrillic "Privet"
$check = [string][char]0x2713                                           # check mark

function Get-Cp1251 {
    try { return [Text.Encoding]::GetEncoding(1251) } catch {
        [Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
        return [Text.Encoding]::GetEncoding(1251)
    }
}

function ConvertTo-Hex { param([byte[]]$Bytes) return (($Bytes | ForEach-Object { '{0:X2}' -f $_ }) -join ' ') }

function Get-RealPython {
    $py = Get-Command python -CommandType Application -ErrorAction SilentlyContinue | Where-Object { $_.Source -notlike '*\WindowsApps\*' } | Select-Object -First 1
    if ($py) { return $py.Source }
    return $null
}

Test 'Get-FileEncoding classifies BOMs, UTF-8, ASCII, legacy and binary' {
    $d = New-TestDir 'enc'
    $u8 = New-Object System.Text.UTF8Encoding $false
    [IO.File]::WriteAllBytes((Join-Path $d 'bom8.txt'), [byte[]](@(0xEF, 0xBB, 0xBF) + $u8.GetBytes("a`n")))
    [IO.File]::WriteAllBytes((Join-Path $d 'le16.txt'), [byte[]](@(0xFF, 0xFE) + [Text.Encoding]::Unicode.GetBytes("a`r`nb`r`n")))
    [IO.File]::WriteAllBytes((Join-Path $d 'be16.txt'), [byte[]](@(0xFE, 0xFF) + [Text.Encoding]::BigEndianUnicode.GetBytes("a`n")))
    [IO.File]::WriteAllBytes((Join-Path $d 'utf8.txt'), $u8.GetBytes("$privet`r`n"))
    [IO.File]::WriteAllBytes((Join-Path $d 'ascii.txt'), $u8.GetBytes("plain`nmixed`r`n"))
    [IO.File]::WriteAllBytes((Join-Path $d 'legacy.txt'), (Get-Cp1251).GetBytes("$privet`n"))
    [IO.File]::WriteAllBytes((Join-Path $d 'bin.dat'), [byte[]](0x50, 0x4B, 0x03, 0x04, 0x00, 0x00, 0x41))
    [IO.File]::WriteAllBytes((Join-Path $d 'empty.txt'), [byte[]]@())
    $r = @{}
    & $getEnc -Path $d | ForEach-Object { $r[[IO.Path]::GetFileName($_.Path)] = $_ }
    Assert-Equal 'utf-8-bom' $r['bom8.txt'].Encoding
    Assert-Equal 'utf-16le-bom' $r['le16.txt'].Encoding
    Assert-Equal 'crlf' $r['le16.txt'].LineEndings
    Assert-Equal 'utf-16be-bom' $r['be16.txt'].Encoding
    Assert-Equal 'utf-8' $r['utf8.txt'].Encoding
    Assert-Equal 'crlf' $r['utf8.txt'].LineEndings
    Assert-Equal 'ascii' $r['ascii.txt'].Encoding
    Assert-Equal 'mixed' $r['ascii.txt'].LineEndings
    Assert-Equal '8bit-legacy' $r['legacy.txt'].Encoding
    Assert-Equal 'lf' $r['legacy.txt'].LineEndings
    Assert-Equal 'binary' $r['bin.dat'].Encoding
    Assert-Equal 'none' $r['empty.txt'].LineEndings
}

Test 'Get-FileEncoding -Recurse skips excluded folders and honours -Include' {
    $d = New-TestDir 'encr'
    $null = New-Item -ItemType Directory (Join-Path $d 'node_modules')
    $null = New-Item -ItemType Directory (Join-Path $d 'src')
    Write-Utf8File (Join-Path (Join-Path $d 'node_modules') 'x.md') 'x'
    Write-Utf8File (Join-Path (Join-Path $d 'src') 'y.md') 'y'
    Write-Utf8File (Join-Path (Join-Path $d 'src') 'z.txt') 'z'
    $names = @(& $getEnc -Path $d -Recurse -Include '*.md' | ForEach-Object { [IO.Path]::GetFileName($_.Path) })
    Assert-Equal 'y.md' ($names -join ',')
}

Test 'Convert-ToUtf8 converts cp1251 text when told the code page' {
    $d = New-TestDir 'conv'
    $f = Join-Path $d 'legacy.txt'
    [IO.File]::WriteAllBytes($f, (Get-Cp1251).GetBytes("$privet`r`n"))
    $res = & $convert -Path $f -From 1251
    Assert-Equal 'cp1251' $res.From
    Assert-True $res.Written 'should write'
    $bytes = [IO.File]::ReadAllBytes($f)
    Assert-Equal (ConvertTo-Hex ((New-Object System.Text.UTF8Encoding $false).GetBytes("$privet`r`n"))) (ConvertTo-Hex $bytes)
}

Test 'Convert-ToUtf8 turns UTF-16LE into UTF-8 and normalizes to LF' {
    $d = New-TestDir 'conv16'
    $f = Join-Path $d 'u16.txt'
    [IO.File]::WriteAllBytes($f, [byte[]](@(0xFF, 0xFE) + [Text.Encoding]::Unicode.GetBytes("a$check`r`nb`r`n")))
    $res = & $convert -Path $f -LineEnding LF
    Assert-Equal 'utf-16le-bom' $res.From
    $text = [IO.File]::ReadAllText($f)
    Assert-Equal "a$check`nb`n" $text
    Assert-Equal 'EF BB BF' (ConvertTo-Hex ((New-Object System.Text.UTF8Encoding $false).GetBytes([string][char]0xFEFF))) 'sanity'
    Assert-True ([IO.File]::ReadAllBytes($f)[0] -ne 0xEF) 'no BOM expected'
}

Test 'Convert-ToUtf8 -Bom adds a BOM, -LineEnding CRLF converts, unchanged files stay untouched' {
    $d = New-TestDir 'convb'
    $f = Join-Path $d 'a.csv'
    Write-Utf8File $f "x,y`n1,2`n"
    $res = & $convert -Path $f -Bom -LineEnding CRLF
    $bytes = [IO.File]::ReadAllBytes($f)
    Assert-Equal 'EF BB BF' (ConvertTo-Hex $bytes[0..2])
    Assert-Equal "x,y`r`n1,2`r`n" ([IO.File]::ReadAllText($f))
    $again = & $convert -Path $f -Bom -LineEnding CRLF
    Assert-True (-not $again.Changed) 'second run should change nothing'
}

Test 'Convert-ToUtf8 -WhatIf writes nothing and binary files are skipped' {
    $d = New-TestDir 'convw'
    $f = Join-Path $d 'u16.txt'
    $orig = [byte[]](@(0xFF, 0xFE) + [Text.Encoding]::Unicode.GetBytes('abc'))
    [IO.File]::WriteAllBytes($f, $orig)
    $res = & $convert -Path $f -WhatIf
    Assert-True $res.Changed 'would change'
    Assert-True (-not $res.Written) 'must not write under -WhatIf'
    Assert-Equal (ConvertTo-Hex $orig) (ConvertTo-Hex ([IO.File]::ReadAllBytes($f)))
    $b = Join-Path $d 'x.bin'
    [IO.File]::WriteAllBytes($b, [byte[]](1, 0, 2))
    $rb = & $convert -Path $b
    Assert-Equal 'binary' $rb.From
    Assert-Equal '01 00 02' (ConvertTo-Hex ([IO.File]::ReadAllBytes($b)))
}

Test 'Enable-Utf8Session sets $OutputEncoding and Python variables in a plain session' {
    $code = ". '$enable' -Quiet; '{0}|{1}|{2}' -f `$OutputEncoding.WebName, `$env:PYTHONUTF8, `$env:PYTHONIOENCODING"
    $r = Invoke-Child -Code $code -NoUtf8Prelude
    Assert-Equal 0 $r.ExitCode $r.StdErr
    Assert-Equal 'utf-8|1|utf-8' $r.StdOut.Trim()
}

Test 'Enable-Utf8Session makes captured Python output survive' -WindowsOnly {
    $py = Get-RealPython
    if (-not $py) { Skip-Test 'needs python' }
    $code = ". '$enable' -Quiet; `$o = & '$py' -c 'print(chr(0x2713))'; [int][char]`$o.Trim()"
    $r = Invoke-Child -Code $code -NoUtf8Prelude -Environment @{ PYTHONUTF8 = $null; PYTHONIOENCODING = $null }
    Assert-Equal '10003' $r.StdOut.Trim() $r.StdErr
}

Test 'without UTF-8 mode, captured Python print of a check mark fails on a legacy code page' -WindowsOnly {
    $py = Get-RealPython
    if (-not $py) { Skip-Test 'needs python' }
    $acp = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage').ACP
    if ($acp -eq '65001') { Skip-Test 'system code page is already UTF-8' }
    $r = Invoke-Process -FilePath $py -ArgumentList @('-c', 'print(chr(0x2713))') -Environment @{ PYTHONUTF8 = $null; PYTHONIOENCODING = $null }
    Assert-True ($r.ExitCode -ne 0) 'expected a failure'
    Assert-Match 'UnicodeEncodeError' $r.StdErr
}

Test 'Get-EncodingReport runs and reports code pages' -WindowsOnly {
    $rows = & $report -Json | ConvertFrom-Json
    $items = @($rows | ForEach-Object { $_.Item })
    Assert-True ($items -contains 'System ANSI code page') 'ANSI row'
    Assert-True ($items -contains 'Console output code page') 'console row'
    $text = & $report -NoProbe
    Assert-Match 'OEM code page' $text
}

Test 'PowerShell 5.1 file defaults are ANSI, UTF-16LE and BOM-UTF-8 (documented gotcha)' -WindowsOnly {
    if ($PSVersionTable.PSVersion.Major -ne 5) { Skip-Test 'Windows PowerShell 5.1 only' }
    $d = New-TestDir 'ps51'
    $code = @"
`$t = -join ([char[]](0x41F, 0x2713))
Set-Content -Path '$d\sc.txt' -Value `$t
'abc' | Out-File '$d\of.txt'
'abc' > '$d\gt.txt'
'abc' | Tee-Object -FilePath '$d\tee.txt' | Out-Null
Set-Content -Path '$d\u8.txt' -Value 'abc' -Encoding UTF8
"@
    $r = Invoke-Child -Code $code
    Assert-Equal 0 $r.ExitCode $r.StdErr
    $sc = [IO.File]::ReadAllBytes("$d\sc.txt")
    Assert-Equal '3F' ('{0:X2}' -f $sc[1]) 'check mark should become ? in the ANSI file'
    Assert-Equal 'FF FE' (ConvertTo-Hex ([IO.File]::ReadAllBytes("$d\of.txt")[0..1]))
    Assert-Equal 'FF FE' (ConvertTo-Hex ([IO.File]::ReadAllBytes("$d\gt.txt")[0..1]))
    Assert-Equal 'FF FE' (ConvertTo-Hex ([IO.File]::ReadAllBytes("$d\tee.txt")[0..1]))
    Assert-Equal 'EF BB BF' (ConvertTo-Hex ([IO.File]::ReadAllBytes("$d\u8.txt")[0..2]))
}

Test 'PowerShell 7 writes UTF-8 without BOM by default' {
    if ($PSVersionTable.PSVersion.Major -lt 7) { Skip-Test 'PowerShell 7 only' }
    $d = New-TestDir 'ps7'
    $f = Join-Path $d 'x.txt'
    'abc' | Out-File $f
    Assert-Equal '61 62 63' (ConvertTo-Hex ([IO.File]::ReadAllBytes($f)[0..2]))
}

Test 'PowerShell 5.1 pipes non-ASCII text to programs as ? by default (documented gotcha)' -WindowsOnly {
    if ($PSVersionTable.PSVersion.Major -ne 5) { Skip-Test 'Windows PowerShell 5.1 only' }
    $py = Get-RealPython
    if (-not $py) { Skip-Test 'needs python' }
    $code = "`$s = -join ([char[]](0x41F, 0x440)); `$s | & '$py' -X utf8 -c 'import sys; print(repr(sys.stdin.read().strip()))'; `$OutputEncoding.WebName"
    $r = Invoke-Child -Code $code -NoUtf8Prelude
    Assert-Match "'\?\?'" $r.StdOut
    Assert-Match 'us-ascii' $r.StdOut
}

Test 'PowerShell 5.1 fails to parse BOM-less UTF-8 scripts with non-ASCII strings (documented gotcha)' -WindowsOnly {
    if ($PSVersionTable.PSVersion.Major -ne 5) { Skip-Test 'Windows PowerShell 5.1 only' }
    $acp = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage').ACP
    if ($acp -notin @('1251', '1252')) { Skip-Test "needs ANSI code page 1251 or 1252, have $acp" }
    $d = New-TestDir 'ps1bom'
    $u8 = New-Object System.Text.UTF8Encoding $false
    $runFile = { param($f) Invoke-Process -FilePath (Get-PowerShellExe) -ArgumentList @('-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File', $f) }
    # Single-quoted Cyrillic: the UTF-8 bytes of U+0442 (D1 82) contain 0x82, read as U+201A, a single quote to PowerShell.
    [IO.File]::WriteAllBytes((Join-Path $d 'single.ps1'), $u8.GetBytes("Write-Output '$privet $check'`n"))
    $bad1 = & $runFile (Join-Path $d 'single.ps1')
    Assert-Match 'TerminatorExpectedAtEndOfString' ($bad1.StdOut + $bad1.StdErr) 'single-quoted Cyrillic'
    # Double-quoted check mark: E2 9C 93 contains 0x93, read as U+201C, a double quote to PowerShell.
    [IO.File]::WriteAllBytes((Join-Path $d 'double.ps1'), $u8.GetBytes("Write-Output `"x $check`"`n"))
    $bad2 = & $runFile (Join-Path $d 'double.ps1')
    Assert-Match 'TerminatorExpectedAtEndOfString' ($bad2.StdOut + $bad2.StdErr) 'double-quoted check mark'
    # The same text with a BOM parses and keeps the character.
    [IO.File]::WriteAllBytes((Join-Path $d 'bom.ps1'), [byte[]](@(0xEF, 0xBB, 0xBF) + $u8.GetBytes("Write-Output ([int][char]`"$check`")`n")))
    $good = & $runFile (Join-Path $d 'bom.ps1')
    Assert-Equal '10003' $good.StdOut.Trim()
}

Test 'PowerShell 5.1 Process stdin starts with a BOM when the console code page is UTF-8 (documented gotcha)' -WindowsOnly {
    if ($PSVersionTable.PSVersion.Major -ne 5) { Skip-Test 'Windows PowerShell 5.1 only' }
    $saved = [Console]::InputEncoding
    try { [Console]::InputEncoding = [Text.Encoding]::UTF8 } catch { Skip-Test 'no console attached' }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = (Get-PowerShellExe)
        $psi.Arguments = '-NoProfile -NonInteractive -Command "$s = [Console]::OpenStandardInput(); $b = New-Object byte[] 8; $n = $s.Read($b, 0, 8); ($b[0..($n-1)] | ForEach-Object { ''{0:X2}'' -f $_ }) -join '' ''"'
        $psi.UseShellExecute = $false
        $psi.RedirectStandardInput = $true
        $psi.RedirectStandardOutput = $true
        $psi.CreateNoWindow = $true
        $p = [Diagnostics.Process]::Start($psi)
        $p.StandardInput.Write('A')
        $p.StandardInput.Close()
        $out = $p.StandardOutput.ReadToEnd().Trim()
        $p.WaitForExit()
    } finally { [Console]::InputEncoding = $saved }
    Assert-Equal 'EF BB BF 41' $out
}

Test 'Convert-ToUtf8 treats a[1].txt literally and never touches a1.txt (review regression)' {
    $d = New-TestDir 'brk'
    $bytes = (Get-Cp1251).GetBytes("$privet`n")
    [IO.File]::WriteAllBytes((Join-Path $d 'a1.txt'), $bytes)
    [IO.File]::WriteAllBytes((Join-Path $d 'a[1].txt'), $bytes)
    $res = Get-Item -LiteralPath (Join-Path $d 'a[1].txt') | & $convert -From 1251
    Assert-True $res.Written 'a[1].txt should be converted'
    Assert-Equal (ConvertTo-Hex $bytes) (ConvertTo-Hex ([IO.File]::ReadAllBytes((Join-Path $d 'a1.txt')))) 'a1.txt must be untouched'
    $enc = & $getEnc -Path (Join-Path $d 'a[1].txt')
    Assert-Equal 'utf-8' $enc.Encoding
}

Test 'Get-FileEncoding keeps valid UTF-8 valid when -MaxBytes cuts a character (review regression)' {
    $d = New-TestDir 'cut'
    $f = Join-Path $d 'big.txt'
    [IO.File]::WriteAllBytes($f, (New-Object System.Text.UTF8Encoding $false).GetBytes($privet + $privet))
    $r = & $getEnc -Path $f -MaxBytes 13
    Assert-Equal 'utf-8' $r.Encoding
}
