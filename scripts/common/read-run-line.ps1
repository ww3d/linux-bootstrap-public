#Requires -Version 7.6

<#
.SYNOPSIS
    The one reader of a run line (.agents/rules/pr.md, section "Test Runs"): dot-sourced by
    test-pr-form.ps1 and test-merge-ready.ps1 so that the form check and the merge gate
    accept and refuse the same lines (ww3d/playbook#818).

.DESCRIPTION
    ConvertFrom-RunLine returns one object for a well-formed line and $null for anything else. A line is
    ten or more fields split on `|`: Run, Head <sha>, Base <sha>, Mode <mode>[ part k/n], the count, red:,
    flaky:, duration, machine, platforms. The count is `-` for a format or publish line, else
    `<selected>/<total>[ skipped <n>]` in digits: `100/-` and a test class name in the count field are
    refused. A part line belongs to a full run, has n of 2 or more, k from 1 to n and more than 0 selected.
#>

function ConvertFrom-RunLine {
    [CmdletBinding()]
    param([Parameter(Mandatory, ValueFromPipeline)][AllowEmptyString()][string] $Text)
    process {
        $line = ($Text -replace '^\s*(?:[-*+]\s+)?', '').Trim().Trim('`')
        if ($line -notmatch '^Run\s*\|') { return $null }
        $field = @($line -split '\|' | ForEach-Object { $_.Trim() })
        if ($field.Count -lt 10) { return $null }
        if ($field[1] -notmatch '^Head\s+([0-9a-fA-F]{7,40})$') { return $null }
        $sha = $Matches[1]
        if ($field[2] -notmatch '^Base\s+(\S+)$') { return $null }
        $basis = $Matches[1]
        if ($field[3] -notmatch '^Mode\s+(full|filtered|format|publish)(?:\s+part\s+(\d+)/(\d+))?$') { return $null }
        $mode = $Matches[1].ToLowerInvariant()
        $isPart = -not [string]::IsNullOrEmpty($Matches[2])
        $part = if ($isPart) { [int]$Matches[2] } else { 0 }
        $of = if ($isPart) { [int]$Matches[3] } else { 0 }
        $chosen = $null; $total = $null; $skipped = [decimal]0
        if ($field[4] -eq '-') {
            if ($mode -notin 'format', 'publish') { return $null }
        } elseif ($mode -eq 'publish' -or $field[4] -notmatch '^(\d+)/(\d+)(?:\s+skipped\s+(\d+))?$') {
            return $null
        } else {
            $chosen = [decimal]$Matches[1]; $total = [decimal]$Matches[2]; $skipped = [decimal]"0$($Matches[3])"
        }
        if ($field[5] -notmatch '^red:\s*(\S.*)$') { return $null }
        $red = $Matches[1]
        if ($field[6] -notmatch '^flaky:\s*(\S.*)$') { return $null }
        $flaky = $Matches[1]
        if ($isPart -and ($mode -ne 'full' -or $of -lt 2 -or $part -lt 1 -or $part -gt $of -or $chosen -eq 0)) { return $null }
        [pscustomobject]@{
            Sha = $sha.ToLowerInvariant(); Basis = $basis; Mode = $mode; Part = $part; Of = $of
            Chosen = $chosen; Total = $total; Skipped = $skipped; Red = $red; Flaky = $flaky
            Duration = $field[7]; Machine = $field[8]; Platform = $field[9]; Text = $line
        }
    }
}
