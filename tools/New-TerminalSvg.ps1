<#
.SYNOPSIS
Renders captured terminal text as an SVG for the README (used for docs/*.svg). No network, no dependencies.

.DESCRIPTION
Colors the status words PASS, WARN, FAIL, INFO, ERROR at the start of a line, dims "fix:" lines,
wraps lines longer than -Columns, and escapes XML. The text is used as captured; nothing is invented.

.EXAMPLE
& .\tools\New-TerminalSvg.ps1 -InputFile out.txt -OutputFile docs\demo.svg -Title 'doctor.ps1' -Command 'powershell -File doctor.ps1'
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$InputFile,
    [Parameter(Mandatory = $true)][string]$OutputFile,
    [string]$Title = 'Windows PowerShell',
    # Shown as the first line, after a PS> prompt.
    [string]$Command = '',
    [int]$Columns = 112,
    [int]$MaxLines = 0,
    [string]$Footer = ''
)

Set-StrictMode -Version 2.0
$ErrorActionPreference = 'Stop'

function ConvertTo-Xml { param([string]$s) return $s.Replace('&', '&amp;').Replace('<', '&lt;').Replace('>', '&gt;') }
# Text content: also turn spaces into no-break spaces, which every SVG renderer keeps (plain spaces
# at the start of a line or in runs get collapsed by some viewers despite xml:space="preserve").
function ConvertTo-SvgText { param([string]$s) return (ConvertTo-Xml $s).Replace(' ', '&#160;') }

$raw = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $InputFile).ProviderPath)
$lines = New-Object System.Collections.Generic.List[string]
if ($Command) { $lines.Add("PS> $Command") }
foreach ($l in ($raw -replace "`r`n", "`n").TrimEnd("`n").Split("`n")) {
    $text = $l.TrimEnd()
    if ($text.Length -le $Columns) { $lines.Add($text); continue }
    $indentLen = $text.Length - $text.TrimStart().Length
    $hang = ' ' * [Math]::Min($indentLen + 4, 30)
    $first = $true
    while ($text.Length -gt 0) {
        $limit = $Columns
        if (-not $first) { $limit = $Columns - $hang.Length }
        if ($text.Length -le $limit) { $chunk = $text; $text = '' }
        else {
            $cut = $text.LastIndexOf(' ', $limit)
            if ($cut -le 0) { $cut = $limit }
            $chunk = $text.Substring(0, $cut)
            $text = $text.Substring($cut).TrimStart()
        }
        if ($first) { $lines.Add($chunk) } else { $lines.Add($hang + $chunk) }
        $first = $false
    }
}
if ($MaxLines -gt 0 -and $lines.Count -gt $MaxLines) { $lines = $lines.GetRange(0, $MaxLines) }
if ($Footer) { $lines.Add(''); $lines.Add($Footer) }

$charW = 7.83
$lineH = 18
$padX = 18
$padTop = 46
$width = [int]($padX * 2 + $Columns * $charW)
$height = $padTop + $lines.Count * $lineH + 18
$colors = @{ PASS = '#3fb950'; WARN = '#d29922'; FAIL = '#f85149'; ERROR = '#f85149'; INFO = '#58a6ff' }

$sb = New-Object System.Text.StringBuilder
[void]$sb.AppendLine('<svg xmlns="http://www.w3.org/2000/svg" width="' + $width + '" height="' + $height + '" viewBox="0 0 ' + $width + ' ' + $height + '" role="img" aria-label="' + (ConvertTo-Xml $Title) + '">')
[void]$sb.AppendLine('  <rect width="100%" height="100%" rx="8" fill="#0d1117"/>')
[void]$sb.AppendLine('  <circle cx="20" cy="18" r="6" fill="#f85149"/><circle cx="40" cy="18" r="6" fill="#d29922"/><circle cx="60" cy="18" r="6" fill="#3fb950"/>')
[void]$sb.AppendLine('  <text x="' + [int]($width / 2) + '" y="22" fill="#8b949e" font-family="Segoe UI, Helvetica, Arial, sans-serif" font-size="13" text-anchor="middle">' + (ConvertTo-Xml $Title) + '</text>')
[void]$sb.AppendLine('  <g font-family="Cascadia Mono, Consolas, ui-monospace, SFMono-Regular, Menlo, monospace" font-size="13" fill="#c9d1d9" style="white-space:pre" xml:space="preserve">')
$y = $padTop
foreach ($line in $lines) {
    $m = [regex]::Match($line, '^(PASS|WARN|FAIL|INFO|ERROR)\b(.*)$')
    if ($line.StartsWith('PS> ')) {
        $body = '<tspan fill="#58a6ff">PS&gt;&#160;</tspan><tspan fill="#e6edf3">' + (ConvertTo-SvgText $line.Substring(4)) + '</tspan>'
    } elseif ($m.Success) {
        $body = '<tspan fill="' + $colors[$m.Groups[1].Value] + '" font-weight="bold">' + $m.Groups[1].Value + '</tspan><tspan>' + (ConvertTo-SvgText $m.Groups[2].Value) + '</tspan>'
    } elseif ($line.TrimStart().StartsWith('fix:')) {
        $body = '<tspan fill="#8b949e">' + (ConvertTo-SvgText $line) + '</tspan>'
    } elseif ($line.StartsWith('Summary:')) {
        $body = '<tspan fill="#e6edf3" font-weight="bold">' + (ConvertTo-SvgText $line) + '</tspan>'
    } else {
        $body = '<tspan>' + (ConvertTo-SvgText $line) + '</tspan>'
    }
    [void]$sb.AppendLine('    <text x="' + $padX + '" y="' + $y + '" xml:space="preserve">' + $body + '</text>')
    $y += $lineH
}
[void]$sb.AppendLine('  </g>')
[void]$sb.AppendLine('</svg>')
$outFull = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutputFile)
[IO.File]::WriteAllText($outFull, $sb.ToString(), (New-Object System.Text.UTF8Encoding $false))
Write-Output "Wrote $outFull ($($lines.Count) lines, ${width}x${height})"
