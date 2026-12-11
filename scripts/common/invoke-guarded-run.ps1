#Requires -Version 7.6

<#
.SYNOPSIS
    Run a command under a hard run limit and end it, with every child process,
    when the limit runs out - the one enforcement of the 3-minute rule
    (.agents/rules/pr.md, section "Test Runs").

.DESCRIPTION
    The limit counts from the start of the command, build included. Windows
    holds the process tree in a Job Object (a child that detaches from its
    parent still ends with the run); Linux and macOS end the whole process
    group, SIGTERM first and SIGKILL after the grace time. Where no process
    group can be made (no setsid) the tree is walked by parent id instead.

    -Kind names the sort of run. `gated` (default) is the 3-minute run and takes
    the default limit of 170 s. Every other kind - nightly, e2e, integration,
    full-before-build - is exempt from 3:00, must name -LimitSec, and the kind
    stands in the end line.

    The script holds no per-test hang guard and reads no repo file: the test tool of
    each stack sets the limit of one test (.agents/tech/<stack>.md). A Pester run is
    named at an abort through the environment variable PLAYBOOK_RUNNING_DIR: the test
    worker writes the block it starts into that folder, and the abort names it.
    At an abort the tests that were running are named from the stack's own
    record (dotnet: the Sequence_*.xml of --blame, tests without Completed;
    Pester: the folder above); a stack without a record gives
    `running: unknown (<stack>)`. A .NET hang adds a line
    `hang: <test> at <file>:<line> (<method>)`; the tool that reads the stack is a
    package whose question is still open, so the position stands as
    `at unknown (package question 1057)`.

    Exit codes: the command's own code when it ended in time (0 green, other
    red); 124 when the limit ended it - never 0, even when the command itself
    answered 0 at the very end; 2 for a call error (bad kind, bad value).
    A command that itself exits 124 is read as a timeout; use another code.
    The last line is always
    `guarded-run: kind=<kind> limit=<n>s elapsed=<n>s result=<ok|red|timeout> exit=<n>`;
    a timeout puts `red: timeout <names>` before it.

.PARAMETER Kind
    gated (default), nightly, e2e, integration or full-before-build.

.PARAMETER LimitSec
    The run limit in seconds. Default 170 for `gated`; mandatory for the other kinds.

.PARAMETER LimitMs
    The limit in milliseconds, for tests; replaces -LimitSec.

.PARAMETER GraceMs
    Time between SIGTERM and SIGKILL on Linux and macOS. Default 10000.

.PARAMETER RepoRoot
    Where the .NET hang records (Sequence_*.xml) are searched at an abort. Default: the current folder.

.PARAMETER Plan
    Print the kind, the limit and the command as JSON and run nothing.

.PARAMETER Command (everything after the options)
    The command and its arguments; everything after the named parameters.

.EXAMPLE
    ./scripts/common/invoke-guarded-run.ps1 -Kind gated pwsh -File ./scripts/check.ps1

.EXAMPLE
    ./scripts/common/invoke-guarded-run.ps1 -Kind nightly -LimitSec 3600 dotnet test
#>

# No param block on purpose: a command such as `dotnet test -v n` carries its own dashes, and
# a bound parameter list would read `-v` as -Verbose. The options in front of the command are
# read here; the first word that is no option starts the command.
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

$Kind = 'gated'; $LimitSec = $null; $LimitMs = $null; $GraceMs = 10000; $RepoRoot = (Get-Location).ProviderPath; $Plan = $false
$kinds = 'gated', 'nightly', 'e2e', 'integration', 'full-before-build'
$position = 0
while ($position -lt $args.Count) {
    $name = [string]$args[$position]
    $takesValue = $name -in '-Kind', '-LimitSec', '-LimitMs', '-GraceMs', '-RepoRoot'
    if ($takesValue -and $position + 1 -ge $args.Count) { [Console]::Error.WriteLine("$name needs a value."); exit 2 }
    $value = if ($takesValue) { [string]$args[$position + 1] } else { $null }
    $number = 0.0
    if ($name -in '-LimitSec', '-LimitMs', '-GraceMs' -and
        -not ([double]::TryParse($value, [System.Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$number) -and ($number -gt 0 -or ($name -eq '-GraceMs' -and $number -eq 0)))) {
        [Console]::Error.WriteLine("$name needs a positive number, is '$value'."); exit 2
    }
    switch ($name) {
        '-Kind' { if ($value -notin $kinds) { [Console]::Error.WriteLine("-Kind is one of: $($kinds -join ', ')."); exit 2 }; $Kind = $value }
        '-LimitSec' { $LimitSec = $number }
        '-LimitMs' { $LimitMs = $number }
        '-GraceMs' { $GraceMs = [int]$number }
        '-RepoRoot' { $RepoRoot = $value }
        '-Plan' { $Plan = $true }
    }
    if ($name -notin '-Kind', '-LimitSec', '-LimitMs', '-GraceMs', '-RepoRoot', '-Plan') { break }
    $position += if ($takesValue) { 2 } else { 1 }
}
$Command = @($args | Select-Object -Skip $position | ForEach-Object { [string]$_ })

if (-not $Command) { [Console]::Error.WriteLine('No command given.'); exit 2 }

# ---- the run limit --------------------------------------------------------
$limitMillis = if ($null -ne $LimitMs) { $LimitMs }
elseif ($null -ne $LimitSec) { $LimitSec * 1000 }
elseif ($Kind -eq 'gated') { 170000 }
else { [Console]::Error.WriteLine("-Kind $Kind needs -LimitSec (only gated has the default 170 s)."); exit 2 }
if ($Kind -eq 'gated' -and $limitMillis -gt 180000) {
    [Console]::Error.WriteLine('-Kind gated ends after 3:00 at the latest; use another kind for a longer run.'); exit 2
}

# ---- stack (names the hang record at an abort) ---------------------------
$leaf = [System.IO.Path]::GetFileNameWithoutExtension($Command[0]).ToLowerInvariant()
$joined = ($Command | ForEach-Object { $_.ToLowerInvariant() }) -join ' '
$stack = if ($leaf -eq 'dotnet' -and $joined -match '(^| )test( |$)') { 'dotnet' } elseif ($leaf -in 'pwsh', 'powershell') { 'pester' } else { 'unknown' }

if ($Plan) {
    [pscustomobject]@{
        Kind = $Kind; LimitMs = $limitMillis; Stack = $stack; Command = @($Command)
    } | ConvertTo-Json -Depth 3
    exit 0
}
# ---- Windows Job Object ---------------------------------------------------
if ($IsWindows -and -not ('GuardedRun.Job' -as [type])) {
    Add-Type -Language CSharp -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace GuardedRun {
  public static class Job {
    [StructLayout(LayoutKind.Sequential)] struct BasicLimit { public long PerProcessUserTimeLimit, PerJobUserTimeLimit; public uint LimitFlags; public UIntPtr MinWs, MaxWs; public uint ActiveProcessLimit; public UIntPtr Affinity; public uint PriorityClass, SchedulingClass; }
    [StructLayout(LayoutKind.Sequential)] struct IoCounters { public ulong a, b, c, d, e, f; }
    [StructLayout(LayoutKind.Sequential)] struct ExtendedLimit { public BasicLimit Basic; public IoCounters Io; public UIntPtr ProcessMemory, JobMemory, PeakProcess, PeakJob; }
    [DllImport("kernel32.dll", CharSet = CharSet.Unicode)] static extern IntPtr CreateJobObject(IntPtr attrs, string name);
    [DllImport("kernel32.dll")] static extern bool SetInformationJobObject(IntPtr job, int cls, ref ExtendedLimit info, int len);
    [DllImport("kernel32.dll")] static extern bool AssignProcessToJobObject(IntPtr job, IntPtr process);
    [DllImport("kernel32.dll")] static extern bool TerminateJobObject(IntPtr job, uint code);
    public static IntPtr Create() {
      IntPtr job = CreateJobObject(IntPtr.Zero, null);
      var info = new ExtendedLimit(); info.Basic.LimitFlags = 0x2000; // KILL_ON_JOB_CLOSE
      if (!SetInformationJobObject(job, 9, ref info, Marshal.SizeOf(info))) throw new System.ComponentModel.Win32Exception();
      return job;
    }
    public static void Assign(IntPtr job, IntPtr process) { if (!AssignProcessToJobObject(job, process)) throw new System.ComponentModel.Win32Exception(); }
    public static void Kill(IntPtr job) { TerminateJobObject(job, 124); }
  }
}
'@
}

$runningDir = Join-Path ([System.IO.Path]::GetTempPath()) "guarded-running-$([guid]::NewGuid().ToString('N'))"
New-Item -ItemType Directory -Path $runningDir -Force | Out-Null

function Get-ChildProcessId {
    param([int] $ParentId)
    foreach ($line in @(& pgrep -P $ParentId 2>$null)) {
        [int]$line
        Get-ChildProcessId -ParentId ([int]$line)
    }
}

# One hit only: /bin and /usr/bin both in PATH would give two, and Source would be an array.
function Find-Setsid { Get-Command setsid -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 }

$setsid = if ($IsWindows) { $null } else { Find-Setsid }
$launch = if ($setsid) { @($setsid.Source, '--') + $Command } else { $Command }
$start = [System.Diagnostics.ProcessStartInfo]::new($launch[0])
foreach ($arg in $launch | Select-Object -Skip 1) { $start.ArgumentList.Add($arg) }
$start.UseShellExecute = $false
# Set on the child's own environment: the caller's process keeps no variable pointing at a deleted folder.
$start.Environment['PLAYBOOK_RUNNING_DIR'] = $runningDir
$start.WorkingDirectory = (Get-Location).ProviderPath

$stopwatch = [System.Diagnostics.Stopwatch]::StartNew()
$job = [IntPtr]::Zero
if ($IsWindows) { $job = [GuardedRun.Job]::Create() }
$process = [System.Diagnostics.Process]::Start($start)
if ($IsWindows) { [GuardedRun.Job]::Assign($job, $process.Handle) }
$startedAt = [datetime]::UtcNow

$timedOut = -not $process.WaitForExit([int][Math]::Max(1, $limitMillis - $stopwatch.ElapsedMilliseconds))
if ($timedOut) {
    # The stack's record is read before the tree is gone.
    $names = [System.Collections.Generic.List[string]]::new()
    foreach ($file in @(Get-ChildItem -LiteralPath $runningDir -File -ErrorAction SilentlyContinue)) {
        $text = Get-Content -LiteralPath $file.FullName -Raw -ErrorAction SilentlyContinue
        if ($text) { $names.Add($text.Trim()) }
    }
    if ($stack -eq 'dotnet') {
        foreach ($sequence in @(Get-ChildItem -Path $RepoRoot -Recurse -Filter 'Sequence_*.xml' -File -ErrorAction SilentlyContinue |
                Where-Object { $_.LastWriteTimeUtc -ge $startedAt.AddSeconds(-1) })) {
            try {
                $xml = [xml](Get-Content -LiteralPath $sequence.FullName -Raw)
                foreach ($test in @($xml.TestSequence.Test | Where-Object { $_ -and $_.Completed -ne 'True' })) { $names.Add([string]$test.Name) }
            } catch { Write-Verbose "Sequence file '$($sequence.Name)' unreadable: $($_.Exception.Message)" }
        }
    }
    # The kill program, not the Stop-Process alias (PSAvoidUsingCmdletAliases); only non-Windows branches use it.
    if (-not $IsWindows) { $kill = (Get-Command -Name kill -CommandType Application -TotalCount 1).Source }
    if ($IsWindows) {
        [GuardedRun.Job]::Kill($job)
    } elseif ($setsid) {
        # `--` before the negative id: without it procps kill exits 0 and signals nothing (#632).
        & $kill -TERM -- "-$($process.Id)" 2>$null
        if (-not $process.WaitForExit($GraceMs)) { & $kill -KILL -- "-$($process.Id)" 2>$null }
    } else {
        $tree = @(Get-ChildProcessId -ParentId $process.Id)
        foreach ($id in $tree + $process.Id) { & $kill -TERM $id 2>$null }
        if (-not $process.WaitForExit($GraceMs)) { foreach ($id in $tree + $process.Id) { & $kill -KILL $id 2>$null } }
    }
    $null = $process.WaitForExit(5000)
    $running = @($names | Where-Object { $_ } | Select-Object -Unique)
    [Console]::Error.WriteLine("red: timeout$(if ($running) { " $($running -join ', ')" })")
    if (-not $running) { [Console]::Error.WriteLine("running: unknown ($stack)") }
    if ($stack -eq 'dotnet' -and $running) {
        [Console]::Error.WriteLine("hang: $($running[0]) at unknown (package question 1057)")
    }
}
$elapsed = [Math]::Round($stopwatch.Elapsed.TotalSeconds, 1)
$exit = if ($timedOut) { 124 } else { $process.ExitCode }
$result = if ($timedOut) { 'timeout' } elseif ($exit -eq 0) { 'ok' } else { 'red' }
Remove-Item -LiteralPath $runningDir -Recurse -Force -ErrorAction SilentlyContinue
[Console]::Error.WriteLine("guarded-run: kind=$Kind limit=$([Math]::Round($limitMillis / 1000, 1))s elapsed=$($elapsed)s result=$result exit=$exit")
exit $exit
