#!/usr/bin/env bash
# Hook suite section: lib/grant-kill.sh, the clone modes, its refusals and the away switch
# Run alone: bash .claude/hooks/tests/cases/guard-kill-grant-clones.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

echo "== lib/grant-kill.sh: the clone modes, the refusals and the away switch (ww3d/playbook#516, #531) =="
if [ -r "/proc/$$/winpid" ] || [ -r "/proc/$$/stat" ]; then
  # shellcheck source=SCRIPTDIR/../guard-kill-grant-setup.sh
  . "$(dirname "${BASH_SOURCE[0]}")/../guard-kill-grant-setup.sh"
  probe g_tool "$g_bin" -c "$g_say"
  probe g_agent "$gclones/c1/bin/claude$g_ext" -c "$g_say"
  probe g_interp "$g_bin" "$gclones/c2/run.sh"
  probe g_above "$g_bin" "$gclones/c3/run.sh" "$gclones/c1/bin/claude$g_ext"
  gs="$fix/scratch"
  for d in req1 req req1x xreq1 req2; do mkdir -p "$gs/$d/bin"; cp "$g_bin" "$gs/$d/bin/bash$g_ext"; done
  cp "$g_bin" "$gs/req1/bin/claude$g_ext"; printf '%s\n' "$g_say" >"$gs/req1/run.sh"
  g_sid="" g_sidcmd="" g_sidpre="" g_sidsub="" g_sidxpre="" g_sidcwd="" g_sidoth="" g_sidagent="" g_cwd="" g_cwd_why=""
  probe g_sid "$gs/req1/bin/bash$g_ext" -c "$g_say"
  probe g_sidcmd "$g_bin" "$gs/req1/run.sh"
  probe g_sidpre "$gs/req/bin/bash$g_ext" -c "$g_say"
  probe g_sidsub "$gs/req1x/bin/bash$g_ext" -c "$g_say"
  probe g_sidxpre "$gs/xreq1/bin/bash$g_ext" -c "$g_say"
  probe g_sidoth "$gs/req2/bin/bash$g_ext" -c "$g_say"
  probe g_sidagent "$gs/req1/bin/claude$g_ext" -c "$g_say"
  # A program outside the clones, started with a relative path from inside a folder: only its working folder tells.
  g_cwd_fds=()
  cwd_probe() { # variable, folder
    printf '%s\n' "$g_say" >"$2/run.sh"
    if [ -r "/proc/$$/winpid" ]; then
      if command -v pwsh >/dev/null 2>&1; then
        printf '%s\n' '[Console]::Out.WriteLine($PID); [Console]::Out.Flush(); Wait-Process -Id '"$(win_of $$)"' -ErrorAction SilentlyContinue' >"$2/run.ps1"
        probe "$1" bash -c 'cd "$1" && exec pwsh -NoProfile -NonInteractive -File ./run.ps1' _ "$2"
        printf -v "$1" '%s' "${!1%$'\r'}"; g_cwd_fds+=("${!1}:${g_fds[-1]}")
      else
        g_cwd_why='no pwsh on this machine'
      fi
    else
      probe "$1" bash -c 'cd "$1" && exec "$2" ./run.sh' _ "$2" "$g_bin"
    fi
  }
  mkdir -p "$gclones/c4"
  cwd_probe g_cwd "$gclones/c4"
  cwd_probe g_sidcwd "$gs/req1"

  # Clone mode: a folder named by the asking session's full id belongs to it (ww3d/playbook#531).
  gr_sid() { # label, expected exit, fragment, pid
    local s; s="$(start_of "$4")"
    gr "$1" "$2" "$3" --pid "$4" --start "$s" --session req1 "${gca[@]}"
    rm -rf "$gd/grants"
  }
  gr_sid 'a program in the session-id folder'        0 "clone: " "$g_sid"
  check_contains 'the session-id folder is named'    "/scratch/req1" "$gr_out"
  gr_sid 'a script in the session-id folder'         0 "clone: " "$g_sidcmd"
  gr_sid 'a folder named by a prefix of the id'      1 'belongs to no clone' "$g_sidpre"
  check_contains 'the refusal names the session-id folder' 'nor to a folder named req1' "$gr_out"
  gr_sid 'a folder with the id inside a longer name' 1 'belongs to no clone' "$g_sidsub"
  gr_sid 'a folder with the id at the end of a longer name' 1 'belongs to no clone' "$g_sidxpre"
  gr_sid "a folder named by another session's id"    1 'belongs to no clone' "$g_sidoth"
  gr_sid 'an AI-agent host in the session-id folder' 1 'is an AI-agent host' "$g_sidagent"

  # Clone mode: the working folder, for a program started with a relative path (pwsh -File ./build.ps1).
  if [ -n "$g_cwd" ]; then
    gr_sid 'a process started with a relative path in a clone' 0 "clone: " "$g_cwd"
    check_contains 'its clone is named by its working folder' "/c4" "$gr_out"
    gr_sid 'a process started with a relative path in the session-id folder' 0 "clone: " "$g_sidcwd"
    check_contains 'the session-id folder is named by its working folder' "/scratch/req1" "$gr_out"
  else
    printf '  skip %-52s %s\n' 'a process started with a relative path' "$g_cwd_why"
  fi
  # Where the working folder cannot be read (the window manager of another account), the refusal says why.
  g_dwm=""
  if [ -r "/proc/$$/winpid" ] && command -v pwsh >/dev/null 2>&1; then
    g_dwm="$(pwsh -NoProfile -NonInteractive -Command '$a = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole("Administrators"); if (-not $a) { (Get-Process dwm -ErrorAction SilentlyContinue | Select-Object -First 1).Id }' 2>/dev/null)"
    g_dwm="${g_dwm//[$'\r\n']/}"
  fi
  if [ -n "$g_dwm" ]; then
    gr_sid 'an unreadable working folder is refused'  1 'belongs to no clone' "$g_dwm"
    check_contains 'the refusal names why the working folder is unknown' 'opening the process failed' "$gr_out"
  else
    printf '  skip %-52s %s\n' 'an unreadable working folder' 'not Windows, no pwsh, elevated, or no dwm.exe'
  fi

  # Refusals of grant-kill.
  gr 'a process that no longer runs'          1 'no longer runs'        --pid 999999999 --start 1 --session req1 "${gca[@]}"
  gr 'a start that differs'                   1 'the number was reused' --pid "$g_copy" --start 1 --session req1 "${gca[@]}"
  s_agent="$(start_of "$g_agent")"
  gr 'an AI-agent host'                       1 'is an AI-agent host'   --pid "$g_agent" --start "$s_agent" --session req1 "${gca[@]}"
  s_above="$(start_of "$g_above")"
  gr 'a process with an AI-agent host below'  1 'AI-agent host below it' --pid "$g_above" --start "$s_above" --session req1 "${gca[@]}"
  g_self="$(win_of $$)"; s_self="$(start_of "$g_self")"
  gr "the granting session's chain"           1 "granting session's process or one of its ancestors" \
    --pid "$g_self" --start "$s_self" --session req1 "${gca[@]}"
  s_tool="$(start_of "$g_tool")"
  gr 'the installed program outside the clones' 1 'belongs to no clone' --pid "$g_tool" --start "$s_tool" --session req1 "${gca[@]}"
  gr '--clones as the root'                   1 'file-system root'      --pid "$g_copy" --start "$s_copy" --session req1 \
    --repo "$grepo" --clones / --reason probe
  gr '--clones as the home folder'            1 'holds the home folder' --pid "$g_copy" --start "$s_copy" --session req1 \
    --repo "$grepo" --clones "$HOME" --reason probe
  gr '--clones without the repo below'        1 'does not lie under --clones' --pid "$g_copy" --start "$s_copy" \
    --session req1 --repo "$fix/elsewhere" --clones "$gclones" --reason probe
  gr 'clone mode needs --clones'              1 '--clones <folder> is required' --pid "$g_copy" --start "$s_copy" \
    --session req1 --repo "$grepo" --reason probe

  # Grants in clone mode.
  s_interp="$(start_of "$g_interp")"
  gr 'an interpreter running a script of a clone' 0 "clone: " --pid "$g_interp" --start "$s_interp" --session req1 "${gca[@]}"
  check_contains 'the clone it belongs to is named' "/c2" "$gr_out"
  rm -rf "$gd"
  # A clone under a Git Bash mount that is no drive (/tmp) stands on the command line in that mount's form.
  g_mnt="$(cygpath -u "$(cygpath -m "$gclones" 2>/dev/null)" 2>/dev/null)" || g_mnt=""
  if [ -n "$g_mnt" ] && [[ $g_mnt != /?/* ]]; then
    g_mntp=""; probe g_mntp "$g_bin" "$g_mnt/c2/run.sh"
    gr 'a script named under a mount that is no drive' 0 "clone: " --pid "$g_mntp" --start "$(start_of "$g_mntp")" \
      --session req1 "${gca[@]}"
    rm -rf "$gd"
  else
    printf '  skip %-52s %s\n' 'a script named under a mount that is no drive' 'no such mount covers the test folder'
  fi

  # The away switch.
  gr '--all without the switch'               1 'only while the away switch stands' --pid "$g_tool" --start "$s_tool" \
    --session req1 --repo "$grepo" --all --keep "$fix/keep" --reason probe
  gr 'a switch over 12 hours'                 1 'at most 12 hours'      --away-on 13 --said 'bin 13 h weg'
  absent_file 'no switch after the refusal'   "$gd/away.json"
  gr 'the switch needs the words'             2 'is required'           --away-on 2
  gr 'the switch for 2 hours'                 0 'away switch on'        --away-on 2 --said 'bin 2 h weg'
  journal_has 'the switch is a journal line with the words' '.action == "away-on" and .said == "bin 2 h weg"'
  gr '--all grants the installed program'     0 'mode: all processes'   --pid "$g_tool" --start "$s_tool" --session req1 \
    --repo "$grepo" --all --keep "$fix/keep" --reason probe
  rm -f "$gd"/grants/*
  gr '--all needs --keep'                     1 'needs --keep'          --pid "$g_tool" --start "$s_tool" --session req1 \
    --repo "$grepo" --all --reason probe
  gr '--all keeps the programs under --keep'  1 'lies under --keep'     --pid "$g_tool" --start "$s_tool" --session req1 \
    --repo "$grepo" --all --keep "${g_bin%/*}" --reason probe
  gr '--all never grants an AI-agent host'    1 'is an AI-agent host'   --pid "$g_agent" --start "$s_agent" --session req1 \
    --repo "$grepo" --all --keep "$fix/keep" --reason probe
  if [ -r "/proc/$$/winpid" ]; then g_core=4; else g_core=1; fi
  gr '--all never grants the system core'     1 "part of the system's core" --pid "$g_core" --start 1 --session req1 \
    --repo "$grepo" --all --keep "$fix/keep" --reason probe
  if [ -r /proc/2/stat ] && [ ! -r "/proc/$$/winpid" ]; then
    gr '--all never grants a kernel thread'   1 "part of the system's core" --pid 2 --start 1 --session req1 \
      --repo "$grepo" --all --keep "$fix/keep" --reason probe
  fi
  gr_now=$((gnow + 7201)) gr 'an expired switch counts as off' 1 'only while the away switch stands' --pid "$g_tool" \
    --start "$s_tool" --session req1 --repo "$grepo" --all --keep "$fix/keep" --reason probe
  gr 'the switch off'                         0 'away switch off'       --away-off --said 'bin zurueck'
  absent_file 'the switch is gone'            "$gd/away.json"
  journal_has 'switching off is a journal line' '.action == "away-off" and .said == "bin zurueck"'
  g_end_probes
  [ "$g_left" = 0 ] || bad 'no probe of the section is left after it' "$g_left" 0
else
  printf '  skip %-52s %s\n' 'grants' 'no /proc on this platform'
fi

finish
