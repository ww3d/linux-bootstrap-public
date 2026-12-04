#Requires -Version 7.6

<#
.SYNOPSIS
    Say whether a FULL state audit is due, and show the numbers behind the
    answer.

.DESCRIPTION
    A full audit (.agents/rules/audit.md, section "State Audit") is due when
    either of two conditions holds; each one prints its actual figure, so the
    verdict can be re-checked by eye (the ids stay a and c):

    a) The repository holds no audit (no docs/audit/state-*.md) and more
       than its first commit and playbook sync PRs. Where every first-parent
       commit after the root commit is a playbook sync PR there is nothing to
       audit; in a shallow clone the history is incomplete, so it is due.
    c) More than N pull requests were merged into the default branch since the
       commit the latest audit names in its `**Commit:**` metadata line. The
       method: squash-merge commits whose subject ends in `(#<n>)` and merge
       commits whose subject starts with `Merge pull request #<n>`, counted
       with `git log --first-parent <commit>..<branch>`. N is 30 unless the
       repository's CLAUDE.md carries a line `Audit threshold: <N>`
       (get-audit-settings.ps1 reads it). When the audit names no readable
       commit, or the commit is not in the history (a shallow clone), the
       figure is not computable; that counts as due, so a gap errs toward the
       audit, and the answer says why.

    A playbook sync PR (a merged PR whose subject matches SyncSubjectPattern of
    get-audit-settings.ps1) counts in neither condition.

    The repository counted is the one -Root holds: pass the checkout of the
    product a design round designs, and name it with -Repo so that a wrong
    checkout ends the run instead of answering for another repository.

    This is an information script, not a gate: the exit code is 0 whatever
    the verdict. Only a broken input (not a git repository, unknown branch,
    unreadable path, a -Repo that is malformed or not the checkout's origin)
    ends it with an error.

.PARAMETER Root
    The repository root. Defaults to the repository this script sits in.

.PARAMETER Repo
    owner/name of the repository to count. The run ends with exit 1 unless
    the origin of -Root is that GitHub repository (https or ssh URL).

.PARAMETER Branch
    The default branch to count on. Defaults to what origin/HEAD points at,
    else a local main or master, else origin's main or master. Where the
    checkout holds none of these (a single-branch clone) the run ends with
    exit 1 and names the fetch that brings the branch in.

.PARAMETER Json
    Serialize the answer as JSON instead of printing it.

.INPUTS
    None.

.OUTPUTS
    [string] the counted repository, one line per condition and the verdict;
    with -Json one object (Repo, Due, Threshold, LatestAudit, Condition[] with
    Id, Due, Figure, Detail, Excluded - the numbers of the sync PRs left out).

.EXAMPLE
    ./scripts/common/get-audit-due.ps1

    The two conditions with their figures.

.EXAMPLE
    ./scripts/common/get-audit-due.ps1 -Root ../product -Repo owner/product

    The same for another repository's checkout, checked against its origin.
#>

[CmdletBinding()]
[OutputType([string])]
param(
    [string] $Root,
    [string] $Repo,
    [string] $Branch,
    [switch] $Json
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $false

$namesRepo = $PSBoundParameters.ContainsKey('Repo')
if ($namesRepo -and $Repo -notmatch '^[A-Za-z0-9-]+/[A-Za-z0-9._-]+\z') { throw "-Repo '$Repo' is no repository name (owner/name)." }

if (-not $Root) { $Root = Split-Path -Path (Split-Path -Path $PSScriptRoot -Parent) -Parent }
if (-not (Test-Path -LiteralPath $Root -PathType Container)) { throw "Repository root not found at '$Root'." }
$Root = (Resolve-Path -LiteralPath $Root).ProviderPath

# Native output decoded as UTF-8, whatever the console code page: `& $withUtf8Output { <call> } <arguments>`.
$withUtf8Output = Join-Path $PSScriptRoot 'invoke-utf8-output.ps1'

$git = {
    param([string[]] $Argument)
    $output = @(& $withUtf8Output { param($GitArgument) & git -C $Root @GitArgument 2>$null } $Argument)
    [pscustomobject]@{ Exit = $LASTEXITCODE; Line = [string[]]@($output | ForEach-Object { "$_" }) }
}
if ((& $git @('rev-parse', '--is-inside-work-tree')).Exit -ne 0) { throw "'$Root' is not a git repository." }

# The checkout's origin names the repository counted; a -Repo it does not name is the wrong checkout.
$origin = "$((& $git @('remote', 'get-url', 'origin')).Line | Select-Object -First 1)"
$originPattern = '^(?:https://(?:[^/@]*@)?github\.com/|ssh://git@github\.com/|git@github\.com:)(?<repo>[A-Za-z0-9-]+/[A-Za-z0-9._-]+?)(?:\.git)?/?$'
$originRepo = if ($origin -match $originPattern) { $Matches['repo'] }
if ($namesRepo -and $originRepo -ne $Repo) {
    # A URL may carry a token before the host or in its query; neither reaches the output.
    $named = if ($originRepo) { "'$originRepo'" } elseif ($origin) { "'$($origin -replace '[?#].*$' -replace '(?<=://)[^/]*@')'" } else { 'nothing (no origin)' }
    throw "-Repo '$Repo' is not the origin of '$Root', which names $named."
}
$countedRepo = if ($namesRepo) { $Repo } elseif ($originRepo) { $originRepo }
elseif ($origin) { 'unknown (origin is no GitHub URL)' } else { 'unknown (no origin)' }

# Threshold, default branch and the merged-PR subject test, shared with get-audit-worklist.ps1.
$settings = & (Join-Path $PSScriptRoot 'get-audit-settings.ps1') -Root $Root -Branch $Branch
$Branch = $settings.Branch
# What brings a branch into a single-branch clone; a shallow one needs its history too, to count back to the audit.
$fetchHint = {
    param([string] $Name)
    $deep = if ((& $git @('rev-parse', '--is-shallow-repository')).Line -contains 'true') { ' --unshallow' }
    "git fetch$deep origin ${Name}:refs/remotes/origin/$Name"
}
if (-not $Branch) {
    throw "No default branch found (origin/HEAD, main, master), as in a single-branch clone. 'git ls-remote --symref origin HEAD' names it; fetch it with '$(& $fetchHint '<name>')' and pass -Branch <name>."
}
# The local branch may lag or be absent in a checkout of another branch; origin's wins when it exists.
$countRef = if ($settings.CountRef) { $settings.CountRef } else { $Branch }
if ((& $git @('rev-parse', '--verify', '--quiet', $countRef)).Exit -ne 0) { throw "Branch '$Branch' not found. A clone without it needs first: $(& $fetchHint $Branch)" }

$condition = [System.Collections.Generic.List[pscustomobject]]::new()
$add = {
    param([string] $Id, [bool] $Due, [string] $Figure, [string] $Detail = '', [long[]] $Excluded = @())
    $condition.Add([pscustomobject]@{ Id = $Id; Due = $Due; Figure = $Figure; Detail = $Detail; Excluded = $Excluded })
}
# The merged PRs among commit subjects: the playbook sync PRs by number, every other one only counted.
$splitPr = {
    param([string[]] $Subject)
    $other = 0
    $sync = [System.Collections.Generic.List[long]]::new()
    foreach ($line in $Subject) {
        if ($line -notmatch $settings.PrSubjectPattern) { continue }
        $number = $Matches[0] -replace '\D'
        if ($line -match $settings.SyncSubjectPattern) { $sync.Add([long]$number) } else { $other++ }
    }
    [pscustomobject]@{ Other = $other; Sync = [long[]]$sync.ToArray() }
}

# --- a) no audit, and more than the first commit and sync PRs -------------
# The UTC stamp in the file name orders the audits.
$auditFolder = Join-Path $Root 'docs/audit'
$auditFile = @(if (Test-Path -LiteralPath $auditFolder -PathType Container) {
        Get-ChildItem -LiteralPath $auditFolder -File | Where-Object Name -match '^state-.+\.md$' | Sort-Object Name
    })
$latest = $auditFile | Select-Object -Last 1
$noAudit = 'no audit in the repository (docs/audit/state-*.md)'
if ($latest) {
    & $add 'a' $false "$($auditFile.Count) audit(s), latest $($latest.Name)"
} else {
    # Newest first, so the last line is the root commit - unless a shallow clone cut the history there.
    $history = @((& $git @('log', '--first-parent', '--format=%H %s', $countRef)).Line)
    $subject = [string[]]@($history | Select-Object -SkipLast 1 | ForEach-Object { ($_ -split ' ', 2)[1] })
    $split = & $splitPr $subject
    $onlySync = $split.Sync.Count -eq $subject.Count
    if ($onlySync -and (& $git @('rev-parse', '--is-shallow-repository')).Line -contains 'true') {
        & $add 'a' $true "$noAudit; shallow clone, history incomplete"
    } elseif ($onlySync) {
        & $add 'a' $false "no audit; since root $($history[-1].Substring(0, 7)) only $($split.Sync.Count) playbook sync PRs -> nothing to audit" '' $split.Sync
    } else {
        & $add 'a' $true $noAudit
    }
}

# --- c) more than N merged PRs since the latest audit's commit -------------
$threshold = $settings.Threshold
if (-not $latest) {
    $holds = if ($condition[0].Due) { ' (condition a holds)' }
    & $add 'c' $false "not computable: no audit, the counting anchor is missing$holds"
} else {
    $commitLine = [regex]::Match((Get-Content -LiteralPath $latest.FullName -Raw),
        '(?m)^[\s>*-]*\*\*Commit:\*\*\s*`?([0-9a-fA-F]{7,40})')
    $sha = if ($commitLine.Success) { $commitLine.Groups[1].Value } else { '' }
    $known = $sha -and (& $git @('cat-file', '-e', "$sha^{commit}")).Exit -eq 0
    if (-not $sha) {
        & $add 'c' $true ('not computable: {0} names no commit in **Commit:** (threshold {1})' -f $latest.Name, $threshold) 'unknown'
    } elseif (-not $known) {
        & $add 'c' $true "not computable: commit $($sha.Substring(0, 7)) not in the history (shallow clone?) (threshold $threshold)" 'unknown'
    } else {
        $split = & $splitPr (& $git @('log', '--first-parent', '--format=%s', "$sha..$countRef")).Line
        & $add 'c' ($split.Other -gt $threshold) `
            "$($split.Other) PRs since $($sha.Substring(0, 7)) (threshold $threshold), $($split.Sync.Count) playbook sync PRs not counted" `
            "counted: squash commits with (#n) in the subject and merge commits 'Merge pull request #n', git log --first-parent $($sha.Substring(0, 7))..$($countRef -replace '^refs/(heads|remotes)/')" `
            $split.Sync
    }
}

$due = @($condition | Where-Object Due).Count -gt 0
$dueId = @($condition | Where-Object Due | ForEach-Object Id)

if ($Json) {
    [pscustomobject]@{
        Repo        = $countedRepo
        Due         = $due
        Threshold   = $threshold
        LatestAudit = if ($latest) { $latest.Name } else { $null }
        Condition   = @($condition)
    } | ConvertTo-Json -Depth 4
    return
}

"repo: $countedRepo"
foreach ($item in $condition) {
    $mark = if ($item.Due) { 'due' } else { 'not due' }
    "$($item.Id): $($item.Figure) -> $mark"
    if ($item.Detail -and $item.Detail -ne 'unknown') { "   ($($item.Detail))" }
}
if ($due) { "Verdict: full audit due ($($dueId -join ', '))" } else { 'Verdict: no full audit due (the quick check is enough)' }
