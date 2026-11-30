<#
.SYNOPSIS
Detects the encoding, BOM and line endings of text files. Read-only.

.DESCRIPTION
For each file prints: Encoding (utf-8, utf-8-bom, utf-16le-bom, utf-16be-bom, utf-32le-bom,
ascii, 8bit-legacy, binary), LineEndings (lf, crlf, cr, mixed, none) and Size.
"8bit-legacy" means the bytes are not valid UTF-8: usually an ANSI code page such as 1252
(Western), 1251 (Cyrillic) or 936 (Chinese GBK). Convert with Convert-ToUtf8.ps1 -From <codepage>.
Works on Windows PowerShell 5.1 and PowerShell 7, on any OS.

.EXAMPLE
& .\Get-FileEncoding.ps1 -Path .\src -Recurse -Include *.py, *.md

.EXAMPLE
& .\Get-FileEncoding.ps1 -Path README.md, data.csv | Format-Table
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)][string[]]$Path,
    [switch]$Recurse,
    # File name patterns to include when a folder is given, e.g. *.ps1, *.md
    [string[]]$Include = @('*'),
    # Folders skipped while recursing.
    [string[]]$ExcludeDir = @('.git', 'node_modules', '.venv', 'venv', '__pycache__', 'dist', 'build', 'target'),
    # Bytes read per file (default 16 MB).
    [int]$MaxBytes = 16MB
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function Get-EncodingInfo {
    param([byte[]]$Bytes)
    $n = $Bytes.Length
    $enc = $null
    $offset = 0
    if ($n -ge 4 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE -and $Bytes[2] -eq 0 -and $Bytes[3] -eq 0) { $enc = 'utf-32le-bom'; $offset = 4 }
    elseif ($n -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) { $enc = 'utf-8-bom'; $offset = 3 }
    elseif ($n -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { $enc = 'utf-16le-bom'; $offset = 2 }
    elseif ($n -ge 2 -and $Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) { $enc = 'utf-16be-bom'; $offset = 2 }

    $text = $null
    if ($enc -eq 'utf-16le-bom') { $text = [Text.Encoding]::Unicode.GetString($Bytes, $offset, $n - $offset) }
    elseif ($enc -eq 'utf-16be-bom') { $text = [Text.Encoding]::BigEndianUnicode.GetString($Bytes, $offset, $n - $offset) }
    elseif ($enc -eq 'utf-32le-bom') { $text = [Text.Encoding]::UTF32.GetString($Bytes, $offset, $n - $offset) }
    else {
        $hasNul = $false
        $highBytes = $false
        for ($i = $offset; $i -lt $n; $i++) {
            if ($Bytes[$i] -eq 0) { $hasNul = $true; break }
            if ($Bytes[$i] -ge 0x80) { $highBytes = $true }
        }
        if ($hasNul) { return [pscustomobject]@{ Encoding = 'binary'; LineEndings = 'n/a' } }
        if (-not $enc) {
            if (-not $highBytes) { $enc = 'ascii' }
            else {
                $strict = New-Object System.Text.UTF8Encoding ($false, $true)
                try { $null = $strict.GetString($Bytes, $offset, $n - $offset); $enc = 'utf-8' } catch { $enc = '8bit-legacy' }
            }
        }
        $text = [Text.Encoding]::GetEncoding(28591).GetString($Bytes, $offset, $n - $offset)  # byte-preserving view for EOL scan
    }

    $crlf = ([regex]::Matches($text, "`r`n")).Count
    $lfOnly = ([regex]::Matches($text, "(?<!`r)`n")).Count
    $crOnly = ([regex]::Matches($text, "`r(?!`n)")).Count
    $kinds = @()
    if ($crlf) { $kinds += 'crlf' }
    if ($lfOnly) { $kinds += 'lf' }
    if ($crOnly) { $kinds += 'cr' }
    $eol = 'none'
    if ($kinds.Count -eq 1) { $eol = $kinds[0] } elseif ($kinds.Count -gt 1) { $eol = 'mixed' }
    return [pscustomobject]@{ Encoding = $enc; LineEndings = $eol }
}

function Get-TargetFiles {
    $files = New-Object System.Collections.Generic.List[string]
    foreach ($p in $Path) {
        if (Test-Path -LiteralPath $p) { $resolved = @((Resolve-Path -LiteralPath $p).ProviderPath) }
        else { $resolved = @(Resolve-Path -Path $p -ErrorAction Stop | ForEach-Object { $_.ProviderPath }) }
        foreach ($r in $resolved) {
            $item = Get-Item -LiteralPath $r -Force
            if (-not $item.PSIsContainer) { $files.Add($item.FullName); continue }
            $stack = New-Object System.Collections.Generic.Stack[string]
            $stack.Push($item.FullName)
            while ($stack.Count -gt 0) {
                $dir = $stack.Pop()
                foreach ($child in (Get-ChildItem -LiteralPath $dir -Force)) {
                    if ($child.PSIsContainer) {
                        $isLink = [bool]($child.Attributes -band [IO.FileAttributes]::ReparsePoint)
                        if ($Recurse -and -not $isLink -and ($ExcludeDir -notcontains $child.Name)) { $stack.Push($child.FullName) }
                        continue
                    }
                    foreach ($pattern in $Include) {
                        if ($child.Name -like $pattern) { $files.Add($child.FullName); break }
                    }
                }
            }
        }
    }
    return $files
}

foreach ($file in (Get-TargetFiles)) {
    $fs = [IO.File]::Open($file, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::ReadWrite)
    try {
        $len = [int][Math]::Min($fs.Length, [int64]$MaxBytes)
        $bytes = New-Object byte[] $len
        $read = 0
        while ($read -lt $len) {
            $got = $fs.Read($bytes, $read, $len - $read)
            if ($got -le 0) { break }
            $read += $got
        }
        $size = $fs.Length
        if ($read -lt $size -and $read -gt 0) {
            # Cut at -MaxBytes: drop a UTF-8 sequence split by the cut so valid files stay valid.
            $i = $read - 1
            $back = 0
            while ($i -ge 0 -and $back -lt 3 -and ($bytes[$i] -band 0xC0) -eq 0x80) { $i--; $back++ }
            if ($i -ge 0 -and $bytes[$i] -ge 0xC0) { $bytes = $bytes[0..([Math]::Max(0, $i - 1))]; if ($i -eq 0) { $bytes = [byte[]]@() } }
        }
    } finally { $fs.Dispose() }
    $info = Get-EncodingInfo -Bytes $bytes
    [pscustomobject]@{ Path = $file; Encoding = $info.Encoding; LineEndings = $info.LineEndings; Size = $size }
}
