<#
.SYNOPSIS
Converts text files to UTF-8 (without BOM by default), optionally normalizing line endings.

.DESCRIPTION
Reads each file, decodes it from its BOM (UTF-8, UTF-16 LE/BE, UTF-32 LE), as UTF-8 when the bytes are
valid UTF-8, or else from the legacy code page given by -From (default: the system ANSI code page on
Windows, 1252 elsewhere), and writes it back as UTF-8. Binary files (containing NUL bytes) are skipped.
Supports -WhatIf: run it first to see what would change.

.EXAMPLE
& .\Convert-ToUtf8.ps1 -Path .\notes.txt -WhatIf

.EXAMPLE
& .\Convert-ToUtf8.ps1 -Path .\legacy.csv -From 1251 -Bom

.EXAMPLE
Get-ChildItem -Recurse -Filter *.sh | & .\Convert-ToUtf8.ps1 -LineEnding LF
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true, Position = 0, ValueFromPipeline = $true, ValueFromPipelineByPropertyName = $true)]
    [Alias('FullName')][string[]]$Path,
    # Code page for files that are not valid UTF-8 and have no BOM: a number (1251, 1252, 936, 866) or a name.
    [string]$From = '',
    # Write a UTF-8 BOM (Excel CSV files, scripts for Windows PowerShell 5.1 with non-ASCII text).
    [switch]$Bom,
    [ValidateSet('Keep', 'LF', 'CRLF')][string]$LineEnding = 'Keep'
)

begin {
    Set-StrictMode -Version 2.0
    $ErrorActionPreference = 'Stop'

    function Get-LegacyEncoding {
        param([string]$Name)
        if (-not $Name) {
            if ([Environment]::OSVersion.Platform -eq [PlatformID]::Win32NT) {
                $acp = (Get-ItemProperty -Path 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage' -Name ACP -ErrorAction SilentlyContinue).ACP
                if ($acp) { $Name = [string]$acp } else { $Name = '1252' }
            } else { $Name = '1252' }
        }
        $key = $Name
        if ($Name -match '^\d+$') { $key = [int]$Name }
        try { return [Text.Encoding]::GetEncoding($key) } catch {
            # PowerShell 7 on .NET: legacy code pages live in an encoding provider.
            [Text.Encoding]::RegisterProvider([Text.CodePagesEncodingProvider]::Instance)
            return [Text.Encoding]::GetEncoding($key)
        }
    }

    function ConvertFrom-Bytes {
        # Returns @(text, sourceName) or $null for binary content.
        param([byte[]]$Bytes)
        $n = $Bytes.Length
        if ($n -ge 4 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE -and $Bytes[2] -eq 0 -and $Bytes[3] -eq 0) { return @([Text.Encoding]::UTF32.GetString($Bytes, 4, $n - 4), 'utf-32le-bom') }
        if ($n -ge 3 -and $Bytes[0] -eq 0xEF -and $Bytes[1] -eq 0xBB -and $Bytes[2] -eq 0xBF) { return @((New-Object System.Text.UTF8Encoding $false).GetString($Bytes, 3, $n - 3), 'utf-8-bom') }
        if ($n -ge 2 -and $Bytes[0] -eq 0xFF -and $Bytes[1] -eq 0xFE) { return @([Text.Encoding]::Unicode.GetString($Bytes, 2, $n - 2), 'utf-16le-bom') }
        if ($n -ge 2 -and $Bytes[0] -eq 0xFE -and $Bytes[1] -eq 0xFF) { return @([Text.Encoding]::BigEndianUnicode.GetString($Bytes, 2, $n - 2), 'utf-16be-bom') }
        if ([Array]::IndexOf($Bytes, [byte]0) -ge 0) { return $null }
        $strict = New-Object System.Text.UTF8Encoding ($false, $true)
        try { return @($strict.GetString($Bytes), 'utf-8') } catch { }
        $legacy = Get-LegacyEncoding $From
        if ($legacy.CodePage -eq 65001) {
            # System-wide UTF-8 is on and the bytes are not valid UTF-8: decoding would replace every
            # bad byte with U+FFFD and lose data. Make the caller name the real code page.
            return @($null, 'invalid-utf8')
        }
        return @($legacy.GetString($Bytes), "cp$($legacy.CodePage)")
    }

    $writer = New-Object System.Text.UTF8Encoding ([bool]$Bom)
}

process {
    foreach ($p in $Path) {
        # An existing literal path wins: a[1].txt must never be read as the wildcard a1.txt.
        if (Test-Path -LiteralPath $p) { $targets = @((Resolve-Path -LiteralPath $p).ProviderPath) }
        else { $targets = @(Resolve-Path -Path $p | ForEach-Object { $_.ProviderPath }) }
        foreach ($full in $targets) {
            if (Test-Path -LiteralPath $full -PathType Container) { continue }
            $bytes = [IO.File]::ReadAllBytes($full)
            $decoded = ConvertFrom-Bytes -Bytes $bytes
            if ($null -eq $decoded) {
                [pscustomobject]@{ Path = $full; From = 'binary'; To = '-'; Changed = $false; Written = $false }
                continue
            }
            if ($decoded[1] -eq 'invalid-utf8') {
                Write-Warning "$full is not valid UTF-8 and the system code page is UTF-8; pass -From <codepage> (for example 1252 or 1251)."
                [pscustomobject]@{ Path = $full; From = 'invalid-utf8'; To = '-'; Changed = $false; Written = $false }
                continue
            }
            $text = $decoded[0]
            if ($LineEnding -eq 'LF') { $text = $text -replace "`r`n", "`n" }
            elseif ($LineEnding -eq 'CRLF') { $text = ($text -replace "`r`n", "`n") -replace "`n", "`r`n" }
            $out = New-Object System.Collections.Generic.List[byte]
            $out.AddRange($writer.GetPreamble())
            $out.AddRange($writer.GetBytes($text))
            $newBytes = $out.ToArray()
            $changed = $true
            if ($newBytes.Length -eq $bytes.Length) {
                $changed = $false
                for ($i = 0; $i -lt $bytes.Length; $i++) { if ($bytes[$i] -ne $newBytes[$i]) { $changed = $true; break } }
            }
            $to = 'utf-8'
            if ($Bom) { $to = 'utf-8-bom' }
            if ($LineEnding -ne 'Keep') { $to += ", $($LineEnding.ToLowerInvariant())" }
            $written = $false
            if ($changed -and $PSCmdlet.ShouldProcess($full, "convert $($decoded[1]) to $to")) {
                [IO.File]::WriteAllBytes($full, $newBytes)
                $written = $true
            }
            [pscustomobject]@{ Path = $full; From = $decoded[1]; To = $to; Changed = $changed; Written = $written }
        }
    }
}
