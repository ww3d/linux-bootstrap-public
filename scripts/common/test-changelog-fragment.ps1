#Requires -Version 7.6

<#
.SYNOPSIS
    Check the changelog fragments of a repository: file name and content against
    changelog-fragment.schema.json.

.DESCRIPTION
    A pull request of type feat, fix or breaking adds one file
    changelog/<UTC stamp>-<slug>.json (.agents/rules/pr.md, "PR / MR Description"). Every file
    under changelog/ (or each -Path) must have a name that matches
    ^\d{4}-\d{2}-\d{2}T\d{4}Z-[a-z0-9-]+\.json$ and a content that passes the schema
    (reasons from get-json-schema-error.ps1). One line `<file>: <reason>` per finding on the
    output; exit 1 with a finding, 0 without - also when the folder does not exist.

.PARAMETER Root
    Repository root holding changelog/. Default: the current directory.

.PARAMETER Path
    The files to check instead of every file under changelog/.

.INPUTS
    None.

.OUTPUTS
    [string] one line per finding.

.EXAMPLE
    ./scripts/common/test-changelog-fragment.ps1 -Path changelog/2026-12-11T0100Z-fast-flow.json
#>

[CmdletBinding()]
[OutputType([string])]
param(
    [string] $Root = '.',
    [string[]] $Path
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$schema = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'changelog-fragment.schema.json') -Raw
$schemaError = Join-Path $PSScriptRoot 'get-json-schema-error.ps1'
$file = if ($PSBoundParameters.ContainsKey('Path')) { @($Path) }
        else {
            $folder = Join-Path $Root 'changelog'
            if (Test-Path -LiteralPath $folder -PathType Container) {
                @(Get-ChildItem -LiteralPath $folder -File -Recurse -Force | Where-Object { -not $_.Name.StartsWith('.') } | ForEach-Object FullName)
            }
        }

$found = 0
foreach ($item in $file) {
    $reason = [System.Collections.Generic.List[string]]::new()
    if ((Split-Path -Leaf $item) -cnotmatch '^\d{4}-\d{2}-\d{2}T\d{4}Z-[a-z0-9-]+\.json$') {
        $reason.Add('the name does not match <UTC stamp>-<slug>.json (YYYY-MM-DDTHHMMZ-slug)')
    }
    if (-not $PSBoundParameters.ContainsKey('Path') -and (Split-Path -Leaf (Split-Path -Parent $item)) -ne 'changelog') {
        $reason.Add('the file lies in a subfolder, it belongs directly under changelog/')
    }
    $text = Get-Content -LiteralPath $item -Raw -ErrorAction SilentlyContinue
    if ($null -eq $text -or -not $text.Trim()) { $reason.Add('the file is empty or cannot be read'); $text = $null }
    else {
        try { $null = $text | ConvertFrom-Json -ErrorAction Stop } catch { $reason.Add("not valid JSON: $($_.Exception.Message)"); $text = $null }
    }
    if ($text -and -not (Test-Json -Json $text -Schema $schema -ErrorAction SilentlyContinue)) {
        $named = try { @(& $schemaError -Json $text -Schema $schema) } catch { @("not parsable as JSON: $($_.Exception.Message)") }
        $reason.Add("violates the schema: $((($named -join '; ') -replace '\s+', ' ').Trim() -replace '^$', 'no single violation could be named')")
    }
    foreach ($why in $reason) { "${item}: $why"; $found++ }
}
if ($found -gt 0) { exit 1 }
