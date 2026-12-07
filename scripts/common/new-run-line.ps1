#Requires -Version 7.6

<#
.SYNOPSIS
    Write the run line of .agents/rules/pr.md "Test Runs" from the result of the real run, so the dev
    pastes it and writes none by hand (ww3d/playbook#818).

.DESCRIPTION
    With -Path it runs `scripts/test.ps1 -Path <files>` itself (under its own run limit), times it, reads the
    summary the run writes and prints one line `Run | Head | Base | Mode filtered | n/n | red: | flaky: |
    m:ss | machine | platform`. With -SummaryPath it reads the summary of a run that already ended (-DurationSec
    then names its time). The line is read back with ConvertFrom-RunLine, the reader of the form check and the
    merge gate; a line they would refuse is an error, exit 2. Exit 1 when the run was red (the line says so),
    else 0. Only a filtered run: a full run gives its lines through scripts/test-parts.ps1.

.PARAMETER Path
    Test files or directories of the filtered run.

.PARAMETER SummaryPath
    The JSON a finished `scripts/test.ps1 -SummaryPath` run wrote; replaces -Path.

.PARAMETER DurationSec
    With -SummaryPath: seconds the run took.

.PARAMETER Head
    Commit of the run. Default HEAD of -Root.

.PARAMETER BaseRef
    Ref of the base branch. Default origin/main; the line carries its short sha.

.PARAMETER Machine
    Free text of the machine and the command. Default: the host name and the command.

.PARAMETER Flaky
    Names of tests that were red once and green on a repeat. Default 0.
#>
[CmdletBinding(DefaultParameterSetName = 'Run')]
param(
    [Parameter(Mandatory, ParameterSetName = 'Run')][string[]] $Path,
    [Parameter(Mandatory, ParameterSetName = 'Summary')][string] $SummaryPath,
    [Parameter(ParameterSetName = 'Summary')][double] $DurationSec = 0,
    [string] $Root = (Split-Path -Parent (Split-Path -Parent $PSScriptRoot)),
    [string] $Head,
    [string] $BaseRef = 'origin/main',
    [string] $Machine,
    [string] $Flaky = '0'
)

$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'read-run-line.ps1')

$short = { param([string] $Ref) $out = @(git -C $Root rev-parse --short=7 --verify "$Ref^{commit}" 2>$null); if ($LASTEXITCODE -ne 0 -or $out.Count -eq 0) { throw "cannot resolve $Ref in $Root" }; $out[0] }
if ($PSCmdlet.ParameterSetName -eq 'Run' -and @(git -C $Root status --porcelain --untracked-files=no).Count) {
    [Console]::Error.WriteLine('uncommitted changes in the working copy: the run would not be the run of the head'); exit 2
}
$exit = 0
$command = ''
if ($PSCmdlet.ParameterSetName -eq 'Run') {
    $SummaryPath = Join-Path ([IO.Path]::GetTempPath()) "run-line-$([guid]::NewGuid().ToString('N')).json"
    $files = ($Path | ForEach-Object { "'$($_ -replace "'", "''")'" }) -join ','
    $command = "./scripts/test.ps1 -Path $($Path -join ', ')"
    $watch = [Diagnostics.Stopwatch]::StartNew()
    & ([Environment]::ProcessPath) -NoProfile -Command "& '$((Join-Path $Root 'scripts/test.ps1') -replace "'", "''")' -Tier Full -Path $files -SummaryPath '$SummaryPath'" | Out-Host
    $exit = $LASTEXITCODE
    $DurationSec = $watch.Elapsed.TotalSeconds
}
try {
    $summary = if (Test-Path -LiteralPath $SummaryPath) { Get-Content -LiteralPath $SummaryPath -Raw | ConvertFrom-Json } else { $null }
} finally {
    if ($PSCmdlet.ParameterSetName -eq 'Run') { Remove-Item -LiteralPath $SummaryPath -ErrorAction SilentlyContinue }
}
# The run's own limit ends it before it writes a summary: the line then says timeout and names the files.
if (-not $summary -and $exit -ne 124) { [Console]::Error.WriteLine("the run left no summary (exit $exit)"); exit 2 }
if (-not $summary) { $summary = [pscustomobject]@{ Passed = 0; Failed = 0; Skipped = 0; Failures = @(); FailedContainers = 0 } }

$red = [System.Collections.Generic.List[string]]::new()
if ($exit -eq 124) { $red.Add("timeout $($Path -join ' ')") }
foreach ($failure in @($summary.Failures)) { $red.Add("$($failure.File): $($failure.Name)") }
if ([int]$summary.FailedContainers -gt 0) { $red.Add("$([int]$summary.FailedContainers) failed container(s)") }
if ($exit -ne 0 -and $red.Count -eq 0) { $red.Add("exit $exit") }
$selected = [int]$summary.Passed + [int]$summary.Failed
$skip = [int]$summary.Skipped
$count = if ($skip -gt 0) { "$selected/$($selected + $skip) skipped $skip" } else { "$selected/$selected" }
$sec = [int][Math]::Round($DurationSec)
$platform = if ($IsWindows) { 'Windows' } else { "$(if ($IsMacOS) { 'macOS' } else { 'Linux' }) ($([Environment]::OSVersion.Version), pwsh $($PSVersionTable.PSVersion))" }
if (-not $Machine) { $Machine = "$([Environment]::MachineName)$(if ($command) { ", $command" })" }
$headSha = & $short $(if ($Head) { $Head } else { 'HEAD' })
$Machine = $Machine -replace '\|', '/'; $Flaky = $Flaky -replace '\|', '/'
$line = 'Run | Head {0} | Base {1} | Mode filtered | {2} | red: {3} | flaky: {4} | {5}:{6:d2} | {7} | {8}' -f
$headSha, (& $short $BaseRef), $count, $(if ($red.Count) { $red -join ', ' -replace '\|', '/' } else { '0' }), $Flaky, [Math]::Floor($sec / 60), ($sec % 60), $Machine, $platform
if (-not (ConvertFrom-RunLine $line)) { [Console]::Error.WriteLine("the line is not well-formed for the form check and the merge gate: $line"); exit 2 }
$line
exit $(if ($red.Count) { 1 } else { 0 })
