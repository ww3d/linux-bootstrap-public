#Requires -Version 7.6

<#
.SYNOPSIS
    Check the form of a pull request and its size before it goes to review: the one script for
    every point a reviewer would otherwise report as form.

.DESCRIPTION
    .agents/rules/pr.md (section "PR / MR Description" and "Task Spec") and .agents/rules/review.md
    leave form and size to this script: red means the PR is not ready for review, and the
    reviewer reports no form point any more. Each finding is one line
    `FORM <path>[:<line>] <point>: <text>`; exit 0 without a finding, 1 with one, 2 when an input
    cannot be read.

    Points:
    - comment-length    - an added comment line over 120 characters in a code file.
    - body-headings     - the five headings of the PR body, in order.
    - body-head         - HINT, never red: the four lines of the head before the first heading (Summary, User impact,
                          Why, Review focus), each present and not empty (.agents/rules/pr.md). The old German
                          terms (Macht, Danach anders, Warum, Schau hin bei) still count up to and including 2026-12-31.
    - body-anchor       - one `Closes`/`Fixes`/`Resolves`/`Refs` line naming the anchor issue.
    - body-closing-line - a closing keyword with a number stands only as a line of its own.
    - body-quantity     - no diff quantities (lines, files, tests, functions) in the body.
    - body-list         - under "Deliberately not changed" and "Open questions" and "Observations"
                          each list item is a link and nothing else.
    - body-terminology  - check-terminology.ps1 -BodyPath is clean.
    - run-line          - a well-formed run line under "How tested" names the head, or an ancestor after which only
                          review ledger commits follow, or the merge stand given as -MergeSha (head plus current base).
    - spec-file         - each task spec the PR adds or changes under docs/tasks/: frontmatter, REQ numbers gapless
                          inside each block of a hundred, each ticked or
                          `not delivered:`, a `Review-Mode:` line whose value is a block of review-modes.md
                          (`hard vN` counts as `hard`; where the file is absent the value is not checked).
    - review-wave       - the evidence of the Review-Mode's waves (mode from the anchor's specs the PR changes,
                          else from its one spec at the head, else from the anchor issue's `Review-Mode:` line, never
                          from the PR body; none declared is `once`): a line of the body with model and the finding
                          count per label issue, nitpick and question, for `hard` the wave report (`Wave <n>`), for
                          every other value but `soft` the counter-wave (`Counter-wave`).
    - changelog         - only where the base holds changelog/: a PR titled feat, fix or with a `!` adds a fragment
                          (changelog-fragment.schema.json); every added fragment passes test-changelog-fragment.ps1;
                          the title type matches the added fragments, as the build rates the version.
                          No fragment is owed where every changed product file under src/ lies in a folder with its
                          own CHANGELOG.md and the PR changes that CHANGELOG.md.
    - anchor-open       - the anchor issue is open.
    - moved-fix         - find-moved-fixes.ps1 reports none.
    - size              - over 1,000 changed lines or 40 files without `Size exception: <reason>`
                          under "## Design" in the anchor issue. Tests (by path or name),
                          files marked `linguist-generated` at the base, and pure renames do not
                          count.

    -Waive "<reason>" with the line `Form check waived: <reason>` under "## Design" of the
    anchor issue turns the run green and says so.

    Online (-Repo and -Pr) reads the PR and the anchor issue over REST and asks the working copy at
    -Root for the diff against the PR's base, fetching the PR's base and head from origin when the clone lacks
    them. Offline (-BodyPath, -AnchorPath, -MovedFixesPath)
    reads files, for tests and for a body copied out of the forge; the diff then comes from -BaseRef
    and -HeadSha in -Root.

.PARAMETER Repo
    owner/name of the repository, with -Pr.

.PARAMETER Pr
    Pull request number, with -Repo.

.PARAMETER BodyPath
    Offline: file holding the PR body.

.PARAMETER AnchorPath
    Offline: JSON `{ "repo", "number", "state", "body" }` of the anchor issue. Absent while the body names an
    anchor means the issue is not read: an `UNREAD` line and exit 2, no finding.

.PARAMETER MovedFixesPath
    Offline: the output of `find-moved-fixes.ps1 -Json`. Absent means the check is not made.

.PARAMETER Root
    Working copy that answers the git questions. Default: the current directory.

.PARAMETER BaseRef
    Offline: the base of the diff. Default origin/main. Online the PR's base commit.

.PARAMETER Title
    Offline: the PR title; without it only the added fragments are checked, not the title rules.
    Online the PR's own title.

.PARAMETER HeadSha
    Offline: the PR head. Default HEAD of -Root.

.PARAMETER MergeSha
    The merge stand (test merge of the head and the current base): a run line at it holds for the head, as in
    test-merge-ready.ps1 -MergeSha, when it is the merge of exactly the head and the base head with the tree that
    git merge-tree builds from them without a conflict.

.PARAMETER BaseSha
    With -MergeSha: the current head of the base branch the merge stand must have as second parent. Default the base
    commit of the diff (online the PR's base.sha, which may lag a moved base).

.PARAMETER Waive
    The reason to let the run pass; the anchor issue must carry the same line.

.PARAMETER Today
    The day the transition end is checked against (UTC); the test hands in its own.

.PARAMETER Json
    Serialize the findings as JSON.

.INPUTS
    None.

.OUTPUTS
    [string] one line per finding (`HINT ...` for a hint, `UNREAD ...` for what could not be read); with -Json
    one object (Ok, Head, Waived, Finding[], Hint[], Unread[]).

.EXAMPLE
    ./scripts/common/test-pr-form.ps1 -Repo ww3d/playbook -Pr 586
#>

[CmdletBinding(DefaultParameterSetName = 'Online')]
[OutputType([string])]
param(
    [Parameter(Mandatory, ParameterSetName = 'Online')][ValidatePattern('^[\w.-]+/[\w.-]+$')][string] $Repo,
    [Parameter(Mandatory, ParameterSetName = 'Online')][ValidateRange(1, [int]::MaxValue)][int] $Pr,
    [Parameter(Mandatory, ParameterSetName = 'Offline')][string] $BodyPath,
    [Parameter(ParameterSetName = 'Offline')][string] $AnchorPath,
    [Parameter(ParameterSetName = 'Offline')][string] $MovedFixesPath,
    [Parameter(ParameterSetName = 'Offline')][string] $BaseRef = 'origin/main',
    [Parameter(ParameterSetName = 'Offline')][string] $HeadSha,
    [Parameter(ParameterSetName = 'Offline')][string] $Title,
    [string] $Root = '.',
    [ValidatePattern('^[0-9a-fA-F]{7,40}$')][string] $MergeSha,
    [ValidatePattern('^[0-9a-fA-F]{7,40}$')][string] $BaseSha,
    [string] $Waive,
    [switch] $Json,
    [datetime] $Today = [datetime]::UtcNow
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$withUtf8Output = Join-Path $PSScriptRoot 'invoke-utf8-output.ps1'
$invokeGh = Join-Path $PSScriptRoot 'invoke-gh.ps1'
. (Join-Path $PSScriptRoot 'read-run-line.ps1')
. (Join-Path $PSScriptRoot 'get-merge-stand.ps1')
$finding = [System.Collections.Generic.List[pscustomobject]]::new()
# A hint is printed and counted nowhere: the exit code stays as the findings leave it.
$hint = [System.Collections.Generic.List[string]]::new()
$add = {
    param([string] $Point, [string] $Text, [string] $Where = '')
    $finding.Add([pscustomobject]@{ Point = $Point; Where = $Where; Text = $Text })
}
# $Feed goes to git's standard input as UTF-8: a list as long as a PR's paths would burst the Windows command line.
$git = {
    param([string[]] $GitArgument, $Feed)
    $text = & $withUtf8Output {
        param($Argument, $Text)
        if ($null -eq $Text) { & git -C $Root -c core.quotepath=off @Argument 2>$null; return }
        $OutputEncoding = [System.Text.UTF8Encoding]::new($false)
        $Text | & git -C $Root -c core.quotepath=off @Argument 2>$null
    } $GitArgument $Feed
    $exitCode = $LASTEXITCODE
    $global:LASTEXITCODE = 0
    [pscustomobject]@{ Ok = $exitCode -eq 0; Line = @($text) }
}
$fail = { param([string] $Message) "test-pr-form: $Message"; exit 2 }
# What could not be read: not a finding, but the run is not green either (exit 2).
$unread = [System.Collections.Generic.List[string]]::new()

# --- Inputs ----------------------------------------------------------------
try {
    if ($PSCmdlet.ParameterSetName -eq 'Online') {
        $reply = & $invokeGh -Argument 'api', "repos/$Repo/pulls/$Pr"
        if ($reply.ExitCode -ne 0) { throw "gh api pulls/$Pr failed: $($reply.Error)" }
        $pull = ($reply.Output -join "`n") | ConvertFrom-Json
        $body = "$($pull.body)"
        $Title = "$($pull.title)"
        $head = "$($pull.head.sha)"
        $baseRef = "$($pull.base.sha)"
        # The working copy may not hold the PR's commits (a clone that never fetched them): fetch what is missing.
        foreach ($sha in @($baseRef, $head)) {
            $present = { (& $git @('cat-file', '-e', "$sha^{commit}")).Ok }
            if (& $present) { continue }
            $null = & $git @('fetch', '--quiet', 'origin', $sha)
            if (-not (& $present)) { $null = & $git @('fetch', '--quiet', 'origin', "refs/pull/$Pr/head") }
            if (-not (& $present)) { $null = & $git @('fetch', '--quiet', 'origin', "$($pull.base.ref)") }
            if (-not (& $present)) { throw "commit $sha is not in the working copy at $Root and could not be fetched from origin" }
        }
    } else {
        $body = Get-Content -LiteralPath $BodyPath -Raw
        $head = if ($HeadSha) { $HeadSha } else { "$((& $git @('rev-parse', 'HEAD')).Line)".Trim() }
        $baseRef = $BaseRef
    }
} catch { & $fail $_.Exception.Message }
$bodyLine = @($body -split "`r?`n")

# The sections of the body: heading text -> its lines (code fences left out everywhere below).
$inFence = $false
$section = ''
$heading = [System.Collections.Generic.List[string]]::new()
$bodyText = [System.Collections.Generic.List[pscustomobject]]::new()
# The run lines also stand in a code block, as .agents/rules/pr.md "Test Runs" shows them and the merge gate reads them.
$runText = [System.Collections.Generic.List[pscustomobject]]::new()
foreach ($raw in $bodyLine) {
    if ($raw -match '^\s{0,3}(```|~~~)') { $inFence = -not $inFence; continue }
    if ($inFence) { $runText.Add([pscustomobject]@{ Section = $section; Text = $raw }); continue }
    if ($raw -match '^\s{0,3}#{1,6}\s+(.*?)\s*#*\s*$') { $section = $Matches[1]; $heading.Add($section); continue }
    $bodyText.Add([pscustomobject]@{ Section = $section; Text = $raw })
    $runText.Add([pscustomobject]@{ Section = $section; Text = $raw })
}

# --- Body: the head for the maintainer (a hint), headings, anchor, closing line, quantities, lists ---------
$headText = @($bodyText | Where-Object { $_.Section -eq '' } | ForEach-Object { $_.Text })
foreach ($pair in @('Summary', 'Macht'), @('User impact', 'Danach anders'), @('Why', 'Warum'), @('Review focus', 'Schau hin bei')) {
    $label = $pair[0]
    # Transition until 2026-12-31 inclusive: the old German term counts as well; only the English one is written.
    $accepted = if ($Today.Date -le [datetime]"2026-12-31") { $pair } else { $pair[0] }
    $term = ($accepted | ForEach-Object { [regex]::Escape($_) }) -join '|'
    $hit = @($headText | Where-Object { $_ -match "^\s*(?:\*\*)?(?:${term}):(?:\*\*)?\s*(.*)$" } | ForEach-Object { $Matches[1].Trim(" `t*") })
    if ($hit.Count -eq 0) { $hint.Add("body-head: the line '${label}:' is missing before the first heading") }
    elseif (-not ($hit -join '')) { $hint.Add("body-head: the line '${label}:' is empty") }
}

# --- Body: headings, anchor, closing line, quantities, lists ------------------
$position = -1
foreach ($name in 'What', 'Deliberately not changed', 'Decisions', 'How tested', 'Open questions') {
    $at = -1
    for ($i = 0; $i -lt $heading.Count; $i++) { if ($heading[$i] -eq $name) { $at = $i; break } }
    if ($at -lt 0) { & $add 'body-headings' "heading '$name' is missing" }
    elseif ($at -lt $position) { & $add 'body-headings' "heading '$name' is out of order" }
    else { $position = $at }
}
# The closing forms of .agents/rules/pr.md "PR / MR Description": Close, Closes, Closed, Fix, Fixes, Fixed, Resolve,
# Resolves, Resolved (an optional colon after the word, several items on one line), and Ref or Refs for the anchor.
$closeWord = 'close[sd]?|fix(?:e[sd])?|resolve[sd]?'
$issueRef = '(?:[\w.-]+/[\w.-]+)?#\d+'
$keyword = "(?i)\b(?:$closeWord)\b:?\s+$issueRef"
$closeItem = "(?:$closeWord)\b:?\s+$issueRef"
$anchorItem = "(?:(?:$closeWord)|refs?)\b:?\s+($issueRef)"
$anchor = @($bodyText | Where-Object { $_.Text -match "(?i)^\s*$anchorItem(?:\s*[,;]\s*(?:(?:$closeWord)|refs?)\b:?\s+$issueRef)*\s*$" } | ForEach-Object { $Matches[1] })
if ($anchor.Count -eq 0) { & $add 'body-anchor' 'no `Closes #N` or `Refs #N` line of its own names the anchor issue' }
foreach ($line in $bodyText) {
    if ($line.Text -match $keyword -and $line.Text -notmatch "(?i)^\s*$closeItem(?:\s*[,;]\s*$closeItem)*\s*$") {
        & $add 'body-closing-line' "a closing keyword with a number stands only as a line of its own: $($line.Text.Trim())"
    }
}
$quantity = '(?i)(?<![\w.#-])\d+(?:[.,]\d{3})*(?![\d.]*\.\d)\s+(?:changed\s+|new\s+|added\s+)?(?:lines?|files?|tests?|functions?|zeilen|dateien)\b'
foreach ($line in $bodyText) {
    $isRun = $line.Text -match '^\s*(?:[-*+]\s+)?`?Run\s*\|'
    if ($line.Section -notmatch '(?i)^How tested\b' -and -not $isRun -and $line.Text -match $quantity) {
        & $add 'body-quantity' "no diff quantities in the body: $($line.Text.Trim())"
    }
}
$link = '\[[^\]]*\]\([^)]*\)|https?://\S+|(?:[\w.-]+/[\w.-]+)?#\d+'
foreach ($line in $bodyText) {
    if ($line.Section -notmatch '(?i)^(?:Deliberately not changed|Open questions|Observations)\b') { continue }
    if ($line.Text -notmatch '^\s*[-*+]\s+(.*)$') { continue }
    $item = $Matches[1].Trim()
    $rest = ($item -replace $link, '') -replace '[\s\p{P}]+', ''
    if ($item -match '^(?i:none|keine)(?:\s+yet)?\.?$') { continue }
    if ($item -notmatch $link -or $rest.Length -gt 0) { & $add 'body-list' "a point here is a link to its carrier and nothing else: $item" }
}
$terminology = Join-Path $PSScriptRoot 'check-terminology.ps1'
$bodyFile = Join-Path ([IO.Path]::GetTempPath()) "pr-form-body-$([guid]::NewGuid().ToString('N')).md"
try {
    Set-Content -LiteralPath $bodyFile -Value $body -NoNewline
    $report = @(& $terminology -Path $Root -BodyPath $bodyFile -BaseRef $baseRef 2>&1)
    if ($LASTEXITCODE -ne 0) { foreach ($row in ($report | Where-Object { "$_".Trim() })) { & $add 'body-terminology' "$row".Trim() } }
    $global:LASTEXITCODE = 0
} finally { Remove-Item -LiteralPath $bodyFile -ErrorAction SilentlyContinue }

# --- Run line -----------------------------------------------------------------
$runHead = @($runText | Where-Object { $_.Section -match '(?i)^How tested\b' } | ForEach-Object {
        $read = ConvertFrom-RunLine $_.Text
        if ($read) { $read.Sha }
    })
# A run line holds for the head, or for an ancestor after which only review ledger commits follow (no run line owed).
# The merge stand (-MergeSha) counts only as the merge of exactly the head and the base head, built without conflict.
$baseHead = & $git @('rev-parse', '--verify', '--quiet', "$(if ($BaseSha) { $BaseSha } else { $baseRef })^{commit}")
$mergeStand = if ($baseHead.Ok -and $baseHead.Line.Count -gt 0) { Get-MergeStand -Git $git -MergeSha $MergeSha -Head $head -BaseHead "$($baseHead.Line[0])".Trim() } else { '' }
$ledgerOnly = '(?i)^docs/decisions/[^/]+-ledger\.jsonl$'
$holdsFor = {
    param([string] $Sha)
    if ($head.StartsWith($Sha, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    if ($mergeStand -and $Sha.Length -ge 7 -and $mergeStand.StartsWith($Sha, [StringComparison]::OrdinalIgnoreCase)) { return $true }
    $full = & $git @('rev-parse', '--verify', '--quiet', "$Sha^{commit}")
    if (-not $full.Ok -or $full.Line.Count -eq 0) { return $false }
    $ancestor = & $git @('merge-base', '--is-ancestor', "$($full.Line[0])", $head)
    if (-not $ancestor.Ok) { return $false }
    $path = & $git @('diff', '--name-only', '--no-renames', "$($full.Line[0])", $head)
    $path.Ok -and @($path.Line | Where-Object { $_.Trim() -and $_ -notmatch $ledgerOnly }).Count -eq 0
}
if ($runHead.Count -eq 0) { & $add 'run-line' 'no well-formed run line under "How tested" (Run | Head | Base | Mode | ... as in .agents/rules/pr.md "Test Runs")' }
elseif (-not (@($runHead | Where-Object { & $holdsFor $_ }).Count)) {
    & $add 'run-line' "no run line names the head $($head.Substring(0, [Math]::Min(7, $head.Length))) (or an ancestor followed only by review ledger commits, or the merge stand -MergeSha)"
}

# --- Diff: size and comment length ----------------------------------------------
$tests = '(?i)(^|/)(tests?|__tests__)/|\.tests?\.\w+$|\.spec\.\w+$|_test\.go$'
$codeFile = '(?i)\.(?:ps1|psm1|psd1|sh|bash|cs|js|jsx|mjs|cjs|ts|tsx|mts|cts|py|rb|rs|go|java|kt|c|h|cpp)$'
$changed = [System.Collections.Generic.List[pscustomobject]]::new()
$numstat = & $git @('diff', '--numstat', '-M', '-z', '--no-ext-diff', "$baseRef...$head")
if (-not $numstat.Ok) { & $fail "git diff $baseRef...$head failed in $Root" }
$token = @(("$($numstat.Line -join "`n")" -split "`0") | Where-Object { $_ -ne '' })
for ($i = 0; $i -lt $token.Count; $i++) {
    $entry = $token[$i].TrimStart("`n")
    if ($entry -notmatch '^(\d+|-)\t(\d+|-)\t(.*)$') { continue }
    $lines = if ($Matches[1] -eq '-') { 0 } else { [int]$Matches[1] + [int]$Matches[2] }
    $path = $Matches[3]
    if ($path -eq '' -and $i + 2 -lt $token.Count) { $path = $token[$i + 2]; $i += 2 }
    $changed.Add([pscustomobject]@{ Path = $path; Lines = $lines; Rename = $Matches[3] -eq '' })
}
$generated = @{}
if ($changed.Count -gt 0) {
    # NUL-separated both ways: any path name survives; the line break pwsh adds after the input is one stray record.
    $attr = & $git @('check-attr', '-z', '--stdin', '--source', $baseRef, 'linguist-generated') ((@($changed.Path) -join "`0") + "`0")
    if (-not $attr.Ok) { $unread.Add('git check-attr failed; generated files count towards the size') }
    $field = "$($attr.Line -join "`n")" -split "`0"
    for ($i = 0; $i + 2 -lt $field.Count; $i += 3) { if ($field[$i + 2] -in 'set', 'true') { $generated[$field[$i]] = $true } }
}
$counted = @($changed | Where-Object { $_.Path -notmatch $tests -and -not $generated.ContainsKey($_.Path) -and -not ($_.Rename -and $_.Lines -eq 0) })
$sumLines = 0
foreach ($item in $counted) { $sumLines += $item.Lines }
$exception = $false

# comment-length: every added comment line over 120 characters in a code file. A comment line is read from the file at
# the head, so a line inside a block comment (<# #> or /* */) counts, and a marker inside a string does not.
$added = @{}
$patch = & $git @('diff', '--no-color', '--no-ext-diff', '-U0', '--no-renames', "$baseRef...$head")
$file = ''; $lineNo = 0
foreach ($row in $patch.Line) {
    if ($row -match '^\+\+\+ b/(.*?)\t?$') { $file = $Matches[1]; continue }
    if ($row -match '^@@ .* \+(\d+)(?:,\d+)? @@') { $lineNo = [int]$Matches[1]; continue }
    if ($row -notmatch '^\+' -or $row -match '^\+\+\+') { continue }
    if ($file -match $codeFile) {
        if (-not $added.ContainsKey($file)) { $added[$file] = [System.Collections.Generic.List[int]]::new() }
        $added[$file].Add($lineNo)
    }
    $lineNo++
}
foreach ($file in $added.Keys) {
    $content = & $git @('show', "${head}:$file")
    if (-not $content.Ok) { $unread.Add("$file could not be read at the head"); continue }
    $isPs = $file -match '(?i)\.(?:ps1|psm1|psd1)$'
    $hash = $file -match '(?i)\.(?:ps1|psm1|psd1|sh|bash|py|rb)$'
    # Block comments exist in PowerShell (<# #>) and the C family (/* */); a shell, Python or Ruby file has none.
    $hasBlock = $isPs -or -not $hash
    $open = if ($isPs) { '<#' } else { '/*' }
    $close = if ($isPs) { '#>' } else { '*/' }
    $marker = if ($hash) { '(?:^|\s)#' } else { '(?:^|\s)//(?:\s|$)' }
    $hereOpen = $null
    $inBlock = $false
    $isComment = @{}
    for ($n = 1; $n -le $content.Line.Count; $n++) {
        $text = "$($content.Line[$n - 1])"
        # A PowerShell here-string holds text, never comments: its lines are skipped up to the closing "@ or '@.
        if ($hereOpen) {
            if ($text.StartsWith($hereOpen)) { $hereOpen = $null }
            continue
        }
        $bare = $text -replace '"[^"]*"|''[^'']*''', ''
        $line = $inBlock
        if ($inBlock) {
            if ($bare.Contains($close)) { $inBlock = $false }
        } elseif ($hasBlock -and $bare -match $(if ($isPs) { '<#' } else { '(?:^|\s)/\*' })) {
            $line = $true
            if (-not $bare.Substring($bare.IndexOf($open) + 2).Contains($close)) { $inBlock = $true }
        }
        if (-not $line) { $line = $bare -match $marker -or (-not $hash -and $bare -match '^\s*\*') }
        if ($line) { $isComment[$n] = $true }
        if ($isPs -and -not $line -and $bare -match '@(["''])\s*$') { $hereOpen = "$($Matches[1])@" }
    }
    foreach ($n in $added[$file]) {
        $text = "$($content.Line[$n - 1])"
        if ($isComment.ContainsKey($n) -and $text.Length -gt 120) {
            & $add 'comment-length' "comment line of $($text.Length) characters, 120 at most" "${file}:${n}"
        }
    }
}

# Changelog fragments: only where the base already holds changelog/. The build rates the version from the
# fragments, so the title type has to agree with what the PR adds (.agents/rules/pr.md, "PR / MR Description").
if ((& $git @('ls-tree', '-d', '--name-only', $baseRef, 'changelog')).Line.Count -gt 0) {
    $hasType = $Title -match '^(?<type>\w+)(?:\([^)]*\))?(?<bang>!)?:'
    $titleType = if ($hasType) { $Matches['type'].ToLowerInvariant() }
    $bang = $hasType -and [bool]$Matches['bang']
    # -M: a renamed old fragment is no new one; a name starting with a dot is a placeholder, no fragment.
    $fragment = @((& $git @('diff', '--name-only', '--diff-filter=A', '-M', "$baseRef...$head", '--', 'changelog/')).Line |
            Where-Object { $_.Trim() -and (Split-Path -Leaf $_) -notlike '.*' })
    # A product folder under src/ with its own CHANGELOG.md keeps it: where every changed product file lies in such a
    # folder and the PR changes that CHANGELOG.md, no fragment is owed. Tests (also a src/<name>.Tests project) are no
    # product files; every path counts, a rename or deletion with its old path (--no-renames).
    $ownLog = $false
    $every = & $git @('diff', '--name-only', '--no-renames', "$baseRef...$head")
    $touched = @($every.Line | Where-Object { $_.Trim() })
    $product = @($touched | Where-Object { $_ -match '^src/' -and $_ -notmatch $tests -and $_ -notmatch '(?i)(^|/)[^/]*\.tests?/' -and ($_ -split '/')[-1] -ne 'CHANGELOG.md' })
    if ($every.Ok -and $product.Count -gt 0) {
        $ownLog = $true
        foreach ($file in $product) {
            $dir = $file -replace '/[^/]*$'
            $log = $null
            while ($dir -match '/' -and -not $log) {
                $probe = "$dir/CHANGELOG.md"
                if ((& $git @('ls-tree', '--name-only', $head, '--', $probe)).Line.Count -gt 0) { $log = $probe }
                $dir = $dir -replace '/[^/]*$'
            }
            if (-not $log -or $touched -notcontains $log) { $ownLog = $false; break }
        }
    }
    if (-not $fragment -and -not $ownLog -and $hasType -and ($bang -or $titleType -in 'feat', 'fix')) {
        & $add 'changelog' 'no fragment under changelog/ for a feat, fix or breaking change'
    }
    $checkFragment = Join-Path $PSScriptRoot 'test-changelog-fragment.ps1'
    $anyBreaking = $false
    foreach ($path in $fragment) {
        if ($path -notmatch '^changelog/[^/]+$') { & $add 'changelog' "${path}: the file lies in a subfolder, it belongs directly under changelog/" }
        $folder = Join-Path ([IO.Path]::GetTempPath()) "pr-form-fragment-$([guid]::NewGuid().ToString('N'))"
        $copy = Join-Path $folder (Split-Path -Leaf $path)
        $content = & $git @('show', "${head}:$path")
        if (-not $content.Ok) { $unread.Add("$path could not be read at the head"); continue }
        try {
            $null = New-Item -ItemType Directory -Path $folder
            [IO.File]::WriteAllText($copy, ($content.Line -join "`n"))
            foreach ($row in @(& $checkFragment -Path $copy)) { & $add 'changelog' ("$row".Replace($copy, $path)) }
            $global:LASTEXITCODE = 0
        } finally { Remove-Item -LiteralPath $folder -Recurse -Force -ErrorAction SilentlyContinue }
        $data = try { $content.Line -join "`n" | ConvertFrom-Json -AsHashtable -ErrorAction Stop } catch { $null }
        if ($data -is [hashtable] -and $data['breaking'] -eq $true) { $anyBreaking = $true }
        if ($data -isnot [hashtable] -or -not $hasType) { continue }
        $why = [System.Collections.Generic.List[string]]::new()
        if ($titleType -eq 'fix' -and -not $bang -and $data['type'] -notin 'fixed', 'security') {
            $why.Add("type '$($data['type'])' is neither fixed nor security")
        }
        if (-not $bang -and $data['breaking'] -eq $true) { $why.Add('breaking is true and the title has no !') }
        if (-not $bang -and $titleType -notin 'feat', 'fix') { $why.Add("a $titleType change without ! owes no fragment") }
        foreach ($reason in $why) { & $add 'changelog' "title type $titleType does not match fragment $path ($reason)" }
    }
    # A `!` makes the build rate a major version, which a fragment with breaking true carries.
    if ($hasType -and $bang -and $fragment -and -not $anyBreaking) {
        & $add 'changelog' "title type $titleType does not match fragment $($fragment[0]) (the title has ! and no fragment says breaking true)"
    }
}

# --- Anchor issue: state, waive, size exception, spec, moved fixes --------------------
$issue = $null
if ($PSCmdlet.ParameterSetName -eq 'Online') {
    if ($anchor.Count -gt 0 -and $anchor[0] -match '^(?:([\w.-]+/[\w.-]+))?#(\d+)$') {
        $issueRepo = if ($Matches[1]) { $Matches[1] } else { $Repo }
        $reply = & $invokeGh -Argument 'api', "repos/$issueRepo/issues/$($Matches[2])"
        try { $issue = if ($reply.ExitCode -eq 0) { ($reply.Output -join "`n") | ConvertFrom-Json } else { $null } } catch { $issue = $null }
    }
} elseif ($AnchorPath) {
    try { $issue = Get-Content -LiteralPath $AnchorPath -Raw | ConvertFrom-Json } catch { & $fail "anchor file unreadable: $($_.Exception.Message)" }
}
$issueBody = if ($issue) { "$($issue.body)" } else { '' }
$designLine = {
    param([string] $Label)
    $in = $false
    foreach ($row in ($issueBody -split "`r?`n")) {
        if ($row -match '^\s{0,3}##\s+(.*?)\s*$') { $in = $Matches[1] -eq 'Design'; continue }
        if ($in -and $row -match "^\s*(?:[-*+]\s+)?$Label\s*(.*?)\s*$") { return $Matches[1] }
    }
    $null
}
if ($issue) {
    if ("$($issue.state)" -ne 'open') { & $add 'anchor-open' "the anchor issue #$($issue.number) is $($issue.state), not open" }
    $exceptionReason = & $designLine 'Size exception:'
    $exception = [bool]$exceptionReason
} elseif ($anchor.Count -gt 0) {
    $unread.Add('the anchor issue could not be read; its open state, a size exception, a waiver and, without a spec of its own, the wave evidence are not checked')
}
if ($sumLines -gt 1000 -or $counted.Count -gt 40) {
    if (-not $exception) {
        & $add 'size' "$sumLines changed lines in $($counted.Count) files (tests, generated files and pure renames left out); over 1,000 lines or 40 files needs a line 'Size exception: <reason>' under '## Design' in the anchor issue"
    }
}

# Spec file: the one the PR adds or changes under docs/tasks/.
$specPath = @(@($changed | ForEach-Object { $_.Path }) | Where-Object { $_ -match '^docs/tasks/.*\.md$' })
# The modes the blocks of review-modes.md define; read at the head, empty (check skipped) where the file is absent.
$modeBlocks = @(@((& $git @('show', "${head}:.claude/skills/pr-poll-review/reference/review-modes.md")).Line) |
        ForEach-Object { if ($_ -match '^##\s+(\w+)\s*$') { $Matches[1] } })
foreach ($spec in $specPath) {
    $raw = (& $git @('show', "${head}:$spec")).Line
    if ($raw.Count -eq 0) { continue }
    $text = $raw -join "`n"
    $front = if ($text -match '(?s)^---\r?\n(.*?)\r?\n---') { $Matches[1] } else { '' }
    foreach ($key in 'repo', 'slug', 'title') { if ($front -notmatch "(?m)^${key}:\s*\S") { & $add 'spec-file' "frontmatter lacks '$key'" $spec } }
    if ($front -notmatch '(?m)^(?:issue|pr):\s*\S') { & $add 'spec-file' "frontmatter lacks 'issue' or 'pr'" $spec }
    $req = @($raw | Where-Object { $_ -match '^\s*[-*+]\s+\[[ xX]\]\s+REQ-\d+' })
    $number = @($req | ForEach-Object { if ($_ -match 'REQ-(\d+)') { [int]$Matches[1] } })
    # Gapless inside each block of a hundred (parallel PRs get fixed ID ranges and IDs are never renumbered).
    foreach ($group in ($number | Group-Object { if ($_ -lt 100) { 0 } else { [Math]::Floor($_ / 100) } })) {
        $ids = @($group.Group | Sort-Object)
        $wanted = @($ids[0]..($ids[0] + $ids.Count - 1))
        if (($ids -join ',') -ne ($wanted -join ',')) { & $add 'spec-file' "REQ numbers have a gap or a duplicate: $($ids -join ',')" $spec }
    }
    $reqLine = @($raw)
    for ($r = 0; $r -lt $reqLine.Count; $r++) {
        if ($reqLine[$r] -notmatch '^\s*[-*+]\s+\[ \]\s+(REQ-\d+)') { continue }
        $id = $Matches[1]
        # The point is its list item with its continuation lines, up to the next list item or a blank line.
        $block = $reqLine[$r]
        for ($k = $r + 1; $k -lt $reqLine.Count -and $reqLine[$k] -match '\S' -and $reqLine[$k] -notmatch '^\s*[-*+]\s'; $k++) { $block += " $($reqLine[$k])" }
        if ($block -notmatch 'not delivered:') { & $add 'spec-file' "$id is neither ticked nor 'not delivered:'" $spec }
    }
    if ($text -notmatch '(?m)^Review-Mode:\s*(\S+)') { & $add 'spec-file' 'no line `Review-Mode: <mode>`' $spec }
    elseif ($modeBlocks.Count -gt 0 -and ($Matches[1] -replace '[`]', '') -notin $modeBlocks) {
        & $add 'spec-file' "Review-Mode '$($Matches[1])' is no block of review-modes.md ($($modeBlocks -join ', '))" $spec
    }
}

# Review waves: the mode comes from the anchor's specs the PR changes, else from its one spec at the head, else from the
# anchor issue; never from the PR body. Without any, `once` (.agents/rules/controller.md, the default).
# The first `Review-Mode:` line of a text outside code fences: at the line start, else as a list item or marked up.
$readMode = {
    param([object[]] $Row)
    $fenced = $false
    $text = @(foreach ($item in $Row) {
            if ("$item" -match '^\s{0,3}(```|~~~)') { $fenced = -not $fenced; continue }
            if (-not $fenced) { "$item" }
        })
    foreach ($start in '^', '^\s*(?:[-*+]\s+)?[*`]*') {
        foreach ($item in $text) {
            if ($item -match "${start}Review-Mode\**:[*``\s]*(\w+)") { return $Matches[1] }
        }
    }
}
$readSpecMode = { param([string] $Path) & $readMode (& $git @('show', "${head}:$Path")).Line }
# A spec is the anchor's by its name (<issue>-<slug>, pr-<N>-<slug>); without an anchor line every changed spec counts.
$own = if ($anchor.Count -gt 0) { "^docs/tasks/(?:pr-)?$($anchor[0] -replace '^.*#')-" } else { '^docs/tasks/' }
$mode = @(foreach ($spec in @($specPath | Where-Object { $_ -match $own })) { & $readSpecMode $spec })
$foreign = $anchor.Count -gt 0 -and $anchor[0] -match '^(.+)#' -and
    $Matches[1] -ne $(if ($PSCmdlet.ParameterSetName -eq 'Online') { $Repo })
if ($mode.Count -eq 0 -and $anchor.Count -gt 0 -and -not $foreign) {
    $atHead = @((& $git @('ls-tree', '--name-only', $head, 'docs/tasks/')).Line | Where-Object { $_ -match $own -and $_ -like '*.md' })
    if ($atHead.Count -eq 1) { $mode = @(& $readSpecMode $atHead[0]) }
}
if ($mode.Count -eq 0) { $mode = @(& $readMode ($issueBody -split "`r?`n")) }
# An anchor issue that could not be read stands under UNREAD: its mode is unknown, not undeclared.
if ($mode.Count -eq 0 -and ($issue -or $anchor.Count -eq 0)) { $mode = @('once') }
# Whether one line of the PR body names the wave, its model and the finding count per label.
$hasWaveLine = {
    param([string] $Name)
    @($runText | Where-Object {
            $_.Text -match $Name -and $_.Text -match '(?i)\b(?:fable|opus|sonnet|haiku)\b' -and
            $_.Text -match '(?i)(?:issues?\D{0,4}\d|\d\s*issues?)' -and
            $_.Text -match '(?i)(?:nitpicks?\D{0,4}\d|\d\s*nitpicks?)' -and
            $_.Text -match '(?i)(?:questions?\D{0,4}\d|\d\s*questions?)' }).Count -gt 0
}
if ($mode -contains 'hard' -and -not (& $hasWaveLine '(?i)(?<![-\w])(?:wave|welle)\s*\d+\b')) {
    & $add 'review-wave' 'Review-Mode hard needs the wave report in the PR body: one line per wave with its number, models, focuses and the finding count per label issue, nitpick and question (0 too)'
}
# Every other value owes the counter-wave, one that is no mode at all included.
$counter = @($mode | Where-Object { $_ -notin 'hard', 'soft' })
if ($counter.Count -gt 0 -and -not (& $hasWaveLine '(?i)\b(?:counter-?wave|gegen-?welle)\b')) {
    & $add 'review-wave' "Review-Mode $($counter -join ', ') needs the counter-wave in the PR body: one line with `"Counter-wave`", its model and the finding count per label issue, nitpick and question (0 too); no declared mode counts as once"
}
# Moved fixes.
$moved = $null
if ($PSCmdlet.ParameterSetName -eq 'Online') {
    $movedScript = Join-Path $PSScriptRoot 'find-moved-fixes.ps1'
    try { $moved = (& $movedScript -Repo $Repo -Pr $Pr -Json | Out-String).Trim() } catch { $moved = $null; $unread.Add("find-moved-fixes.ps1 failed: $($_.Exception.Message)") }
    $global:LASTEXITCODE = 0
} elseif ($MovedFixesPath) {
    try { $moved = Get-Content -LiteralPath $MovedFixesPath -Raw } catch { & $fail "moved-fixes file unreadable: $($_.Exception.Message)" }
}
if ($moved) {
    try { $parsed = @($moved | ConvertFrom-Json) } catch { & $fail "moved-fixes input is no JSON: $($_.Exception.Message)" }
    foreach ($h in @($parsed | Where-Object { "$($_.Result)" -eq 'moved-fix' })) {
        & $add 'moved-fix' "$($h.Text) (names $($h.File), carrier $($h.Carrier))" "$($h.Carrier):$($h.Line)"
    }
    foreach ($h in @($parsed | Where-Object { "$($_.Result)" -eq 'unavailable' })) { $unread.Add("moved fixes not checked: $($h.Text)") }
} elseif ($PSCmdlet.ParameterSetName -eq 'Online' -and $unread.Count -eq 0) { $unread.Add('find-moved-fixes.ps1 returned nothing') }

# --- Waive and result ----------------------------------------------------------------
$waived = $false
if ($Waive) {
    if ((& $designLine 'Form check waived:') -eq $Waive) { $waived = $true }
    else { & $add 'waive' "-Waive needs the line 'Form check waived: $Waive' under '## Design' in the anchor issue" }
}
$ok = $finding.Count -eq 0 -or ($waived -and @($finding | Where-Object Point -eq 'waive').Count -eq 0)
if ($Json) {
    [pscustomobject]@{ Ok = $ok; Head = $head; Waived = $waived; Finding = @($finding); Hint = @($hint); Unread = @($unread) } | ConvertTo-Json -Depth 4
} else {
    foreach ($item in $finding) { "FORM $(if ($item.Where) { "$($item.Where) " })$($item.Point): $($item.Text)" }
    foreach ($item in $hint) { "HINT $item" }
    foreach ($item in $unread) { "UNREAD $item" }
    if ($waived) { "Form check waived: $Waive" }
    elseif ($ok -and $unread.Count -eq 0) { 'Form: ok' }
}
if (-not $ok) { exit 1 }
if ($unread.Count -gt 0) { exit 2 }
