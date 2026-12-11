#Requires -Version 7.6

<#
.SYNOPSIS
    Resolve what the audit scripts count with: the PR threshold, the default
    branch and the patterns that tell a merged PR and a playbook sync PR from
    any other commit.

.DESCRIPTION
    get-audit-due.ps1 and get-audit-worklist.ps1 both count merged pull requests
    against a threshold on the default branch. Each used to carry its own copy of
    the threshold regex, the default-branch lookup and the `(#n)` subject test,
    kept in step by a comment. Both now call this script, so one repository gives
    the same figures in both.

    - Threshold: 30, or the number of a line `Audit threshold: <N>` in the
      repository's CLAUDE.md.
    - FullRun, GuardClasses, FilteredRun, Build, GoLive: the text of the fields
      `**Full run:**`, `**Guard classes:**`, `**Filtered run:**`, `**Build:**` and `**Go-live:**` of the
      CLAUDE.md section "Test Runs and Audit" (a field reaches to the next
      bullet, heading or blank line); $null when absent.
    - Platforms: the platform names listed after `platforms:` in the full-run
      field, split by the platform rule below - "Windows (pwsh 7.6, Git
      Bash) and Linux (...)" gives Windows, Linux; empty when none is named.

    THE PLATFORM RULE, one for every platform list - this field and the
    platform field of a run line, which test-merge-ready.ps1 splits through
    -PlatformList: backticks and parenthesised remarks dropped, the list ended
    at the first sentence end (a `.` before a blank or the end, so prose after
    it names no platform), split at `,` `+` `/` `&` and the words "and" /
    "und", the first word of each item; names compare case-insensitively, a
    repeat is dropped.

    - Branch: -Branch, else what origin/HEAD points at, else a local main or
      master, else origin's main or master; $null when none exists.
    - CountRef: the ref to count on - origin's branch when it exists (the local
      one may lag or be absent), else the local one; $null when neither exists.
    - PrSubjectPattern: a commit subject counts as a merged PR when it ends in
      `(#<n>)` (squash merge) or starts with `Merge pull request #<n>` (merge
      commit).
    - SyncSubjectPattern: the subject of a playbook sync PR
      (`chore(playbook-sync):`); the audit scripts leave these out of every
      count. The one place of that pattern.

    This script is deliberately SELF-CONTAINED - it imports no module, because
    it is mirrored into every consumer via scripts/common/.

.PARAMETER Root
    The repository root. Defaults to the repository this script sits in.

.PARAMETER Branch
    The branch to count on, instead of the default branch.

.PARAMETER PlatformList
    A platform list to split by the platform rule; the script then returns
    only the names ([string[]]) and reads no repository.

.INPUTS
    None.

.OUTPUTS
    [pscustomobject] with Threshold ([int]), Branch, CountRef, PrSubjectPattern,
    SyncSubjectPattern, FullRun, Platforms ([string[]]), FilteredRun, GuardClasses, Build and GoLive;
    with -PlatformList the names as [string].

.EXAMPLE
    (./scripts/common/get-audit-settings.ps1).Threshold

    The number of merged PRs after which a full audit is due.

.EXAMPLE
    ./scripts/common/get-audit-settings.ps1 -PlatformList 'Windows (pwsh 7.6)/Linux'

    Windows and Linux.
#>

[CmdletBinding(DefaultParameterSetName = 'Settings')]
[OutputType([pscustomobject], ParameterSetName = 'Settings')]
[OutputType([string], ParameterSetName = 'Split')]
param(
    [Parameter(ParameterSetName = 'Settings')][string] $Root,
    [Parameter(ParameterSetName = 'Settings')][string] $Branch,
    [Parameter(Mandatory, ParameterSetName = 'Split')][AllowEmptyString()][string] $PlatformList
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

# The platform rule (help, "THE PLATFORM RULE"): the one split for the full-run field and a run line's platform field.
$splitPlatform = {
    param([string] $Text)
    $text = $Text -replace '`', ''
    while ($text -match '\([^()]*\)') { $text = $text -replace '\([^()]*\)', ' ' }
    # After the remarks are gone, so a full stop inside one ("pwsh 7.6. Git Bash") does not end the list.
    $text = ($text -split '\.(?=\s|$)', 2)[0]
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($item in ($text -split '(?i)[,+/&]|\band\b|\bund\b')) {
        $word = [regex]::Match($item, '[\p{L}\p{N}][\p{L}\p{N}_.-]*')
        if (-not $word.Success) { continue }
        $name = $word.Value.TrimEnd('.')
        # -notcontains compares case-insensitively.
        if ($names -notcontains $name) { $names.Add($name) }
    }
    [string[]]$names.ToArray()
}
if ($PSCmdlet.ParameterSetName -eq 'Split') {
    & $splitPlatform $PlatformList
    return
}

if (-not $Root) { $Root = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent }

$threshold = 30
$claudeText = ''
$claudeFile = Join-Path $Root 'CLAUDE.md'
if (Test-Path -LiteralPath $claudeFile -PathType Leaf) {
    $claudeText = (Get-Content -LiteralPath $claudeFile -Raw) -replace "`r`n", "`n"
    $override = [regex]::Match($claudeText, '(?mi)^[\s>*`-]*Audit threshold:[*`]{0,2}\s*(\d+)')
    if ($override.Success) { $threshold = [int]$override.Groups[1].Value }
}

# The text of a `- **<Name>:** ...` field of the test-run section: everything after the label up to the next
# bullet, heading or blank line, its lines joined; $null when the field is absent or empty.
$fieldText = {
    param([string] $Name)
    $label = [regex]::Escape($Name)
    $match = [regex]::Match($claudeText, "(?mi)^[ \t>]*[-*][ \t]+\*\*${label}:\*\*(?<rest>[^\n]*(?:\n(?![ \t]*(?:[-*+][ \t]|#|>?[ \t]*\n|$))[^\n]*)*)")
    if (-not $match.Success) { return $null }
    $text = ($match.Groups['rest'].Value -replace '\s+', ' ').Trim()
    if ($text) { $text } else { $null }
}
$fullRun = & $fieldText 'Full run'
$guardClasses = & $fieldText 'Guard classes'
$filteredRun = & $fieldText 'Filtered run'
$build = & $fieldText 'Build'
$goLive = & $fieldText 'Go-live'

# The platforms named after `platforms:` in the full-run field, split by the platform rule.
$platforms = [string[]]@()
if ($fullRun) {
    $list = [regex]::Match($fullRun, '(?i)\bplatforms:\s*(?<list>.+)$')
    if ($list.Success) { $platforms = [string[]]@(& $splitPlatform $list.Groups['list'].Value) }
}

# Native output decoded as UTF-8, whatever the console code page: `& $withUtf8Output { <call> } <arguments>`.
$withUtf8Output = Join-Path $PSScriptRoot 'invoke-utf8-output.ps1'

# The refs among the named ones that exist, in one git call; a ref name is matched exactly.
$existingRef = {
    param([string[]] $Ref)
    $name = @(& git -C $Root for-each-ref '--format=%(refname)' @Ref 2>$null)
    @($Ref | Where-Object { $name -ccontains $_ })
}

$countRef = $null
try {
    $existing = $null
    if (-not $Branch) {
        $Branch = "$(& $withUtf8Output { & git -C $Root symbolic-ref --short refs/remotes/origin/HEAD 2>$null })".Trim() -replace '^origin/', ''
        if (-not $Branch) {
            # Both guesses and their remote twins in one call: the count ref below needs no second one.
            $existing = & $existingRef @('refs/heads/main', 'refs/heads/master', 'refs/remotes/origin/main', 'refs/remotes/origin/master')
            # A local branch first; a single-branch clone may hold only origin's.
            $Branch = foreach ($ref in $existing | Sort-Object { $_ -notlike 'refs/heads/*' }, { $_ -notlike '*/main' }) {
                $ref -replace '^.*/'; break
            }
        }
    }
    if ($Branch) {
        $wanted = "refs/remotes/origin/$Branch", "refs/heads/$Branch"
        if ($null -eq $existing -or $Branch -cnotin 'main', 'master') { $existing = & $existingRef $wanted }
        $countRef = $wanted | Where-Object { $existing -ccontains $_ } | Select-Object -First 1
    }
} catch {
    $countRef = $null
}
$global:LASTEXITCODE = 0

[pscustomobject]@{
    Threshold          = $threshold
    Branch             = if ($Branch) { "$Branch" } else { $null }
    CountRef           = $countRef
    PrSubjectPattern   = '\(#\d+\)\s*$|^Merge pull request #\d+'
    SyncSubjectPattern = '^chore\(playbook-sync\):'
    FullRun            = $fullRun
    Platforms          = $platforms
    FilteredRun        = $filteredRun
    GuardClasses       = $guardClasses
    Build              = $build
    GoLive             = $goLive
}
