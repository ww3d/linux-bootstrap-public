#Requires -Version 7.6

<#
.SYNOPSIS
    The one check of a merge stand (.agents/rules/pr.md, section "Test Runs"): dot-sourced by
    test-pr-form.ps1 and test-merge-ready.ps1 so that the form check and the merge gate accept the same
    stand (ww3d/playbook#851).

.DESCRIPTION
    Get-MergeStand returns the full sha of the merge stand, or '' when it does not count. It counts only as
    the merge of exactly the head and the base head (second and third field of `git rev-list --parents`),
    with the tree that `git merge-tree --write-tree` builds from them without a conflict: no own conflict
    resolution, no further edit. -Git is the caller's git runner: it takes the argument list and returns
    an object with Ok and Line.
#>

function Get-MergeStand {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        [Parameter(Mandatory)][scriptblock] $Git,
        [string] $MergeSha,
        [string] $Head,
        [string] $BaseHead
    )
    if (-not ($MergeSha -and $Head -and $BaseHead)) { return '' }
    $same = { param([string] $A, [string] $B) $A.Length -ge 7 -and $B.Length -ge 7 -and ($A.StartsWith($B, [StringComparison]::OrdinalIgnoreCase) -or $B.StartsWith($A, [StringComparison]::OrdinalIgnoreCase)) }
    $parent = @((& $Git @('rev-list', '--parents', '-n', '1', $MergeSha)).Line | ForEach-Object { "$_".Trim() -split '\s+' })
    if ($parent.Count -ne 3 -or -not (& $same $parent[0] $MergeSha) -or -not (& $same $parent[1] $Head) -or -not (& $same $parent[2] $BaseHead)) { return '' }
    $built = & $Git @('merge-tree', '--write-tree', $parent[1], $parent[2])
    $tree = & $Git @('rev-parse', "$($parent[0])^{tree}")
    if ($built.Ok -and $tree.Ok -and "$($built.Line[0])".Trim() -eq "$($tree.Line[0])".Trim()) { return $parent[0] }
    ''
}
