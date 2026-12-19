#Requires -Version 7.6

<#
.SYNOPSIS
    Split the lines of a list file (`backlog.md`, `roadmap.md`) into its points.

.DESCRIPTION
    The one reading of a list point, shared by get-audit-worklist.ps1 (source `backlog`) and
    convert-list-lines.ps1 (ww3d/playbook#890): a point is a list item at the left margin (`-`, `*`, `+`,
    `1.` or `1)`) with its follow-up lines; it ends at the next list item, a blank line, a heading or a code
    fence. A fence and everything inside it is no point. Lines up to the first `---` rule are the head of the
    file; no point starts there. Each point carries the text of the nearest heading above it as `Block`
    (empty where none stands above).

    This script is deliberately SELF-CONTAINED - it imports no module, because it is mirrored into every
    consumer via scripts/common/.

.PARAMETER Line
    The lines of the file, without line breaks.

.PARAMETER WithHead
    Read the list items before the first `---` rule as points too. The audit leaves them out (they are rules of the
    file);
    a move of the file to issues must not lose one.

.INPUTS
    None.

.OUTPUTS
    [pscustomobject] one per point, in file order: Start and End (0-based line indexes, both included), Block and Struck
    (the first line begins with a struck-through text, after an optional bold label).

.EXAMPLE
    ./scripts/common/get-list-points.ps1 -Line (Get-Content docs/backlog.md)

    The points of the file with their first and last line.
#>

[CmdletBinding()]
[OutputType([pscustomobject])]
param(
    [Parameter(Mandatory)][AllowEmptyCollection()][AllowEmptyString()][string[]] $Line,
    [switch] $WithHead
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$options = [System.Text.RegularExpressions.RegexOptions]::Compiled
$itemStart = [regex]::new('^(?:[-*+]|\d+[.)])\s', $options)
$rule = [regex]::new('^-{3,}\s*$', $options)
$fence = [regex]::new('^\s*(?:```|~~~)', $options)
$heading = [regex]::new('^\s{0,3}#{1,6}(?:\s+(.*?)(?:\s+#+)?)?\s*$', $options)
$headingStart = [regex]::new('^\s{0,3}#{1,6}\s', $options)
$blank = [regex]::new('^\s*$', $options)
# A point whose first words are struck through (after an optional bold label) is one the list has settled.
$struck = [regex]::new('^(?:[-*+]|\d+[.)])\s+(?:\*\*[^*]+\*\*\s*[-\u2013\u2014:]*\s*)?~~', $options)

$headEnd = -1
if (-not $WithHead) { for ($i = 0; $i -lt $Line.Count; $i++) { if ($rule.IsMatch($Line[$i])) { $headEnd = $i; break } } }
$inFence = $false
$start = -1
$block = ''
$startBlock = ''
for ($i = 0; $i -le $Line.Count; $i++) {
    $text = if ($i -lt $Line.Count) { $Line[$i] } else { '' }
    $isFence = $fence.IsMatch($text)
    $isItem = $itemStart.IsMatch($text)
    $isHeading = $headingStart.IsMatch($text)
    if (($isFence -or $inFence -or $isItem -or $isHeading -or $blank.IsMatch($text)) -and $start -ge 0) {
        [pscustomobject]@{ Start = $start; End = $i - 1; Block = $startBlock; Struck = $struck.IsMatch($Line[$start]) }
        $start = -1
    }
    if ($isFence) { $inFence = -not $inFence; continue }
    if ($inFence) { continue }
    if ($isHeading) { $block = "$($heading.Match($text).Groups[1].Value)".Trim(); continue }
    if ($isItem -and $i -gt $headEnd) { $start = $i; $startBlock = $block }
}
