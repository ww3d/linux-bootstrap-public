#!/usr/bin/env bash
# Hook suite section: guard-kill.sh and lib/grant-kill.sh, the orchestrator's grant, fail-open and cost
# Run alone: bash .claude/hooks/tests/cases/guard-kill-grant.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

echo "== guard-kill.sh + lib/grant-kill.sh: the orchestrator's grant, one ending per process (ww3d/playbook#516, #531) =="
if [ -r "/proc/$$/winpid" ] || [ -r "/proc/$$/stat" ]; then
  # shellcheck source=SCRIPTDIR/../guard-kill-grant-setup.sh
  . "$(dirname "${BASH_SOURCE[0]}")/../guard-kill-grant-setup.sh"
  # A probe that also names its own MSYS number, so the test can end it; folders named by session ids.
  g_say2='read -r w 2>/dev/null </proc/$$/winpid || w=$$; echo "$w $$"; '"$g_hold"
  if [ -n "$s_copy" ]; then ok 'the denial names the start of a foreign process' "$s_copy"
  else gk req0 "Stop-Process -Id $g_copy"; bad 'the denial names the start of a foreign process' "$gk_out" 'a start'; fi
  gkv 'a foreign process without a grant is denied'   deny  req1 "Stop-Process -Id $g_copy" \
    "bash .claude/hooks/lib/grant-kill.sh --pid $g_copy --start $s_copy --session req1 --repo '$grepo' --clones <clones-folder>"
  check_contains 'the denial sends the question on to the orchestrator' 'it goes on to the orchestrator' "$gk_out"
  check_contains 'the denial says to run the same command once more' 'run the same command once more' "$gk_out"
  check_not_contains 'the owner no longer runs it itself' 'runs the command itself' "$gk_out"
  check_not_contains 'without a grant no grant reason' 'No grant passes' "$gk_out"
  # A value parameter is no target, so the grant check runs and the denial names the ready command.
  gkv 'without a grant, -ErrorAction Stop is denied with the command' deny req1 "Stop-Process -Id $g_copy -ErrorAction Stop" \
    "bash .claude/hooks/lib/grant-kill.sh --pid $g_copy --start $s_copy --session req1 --repo '$grepo'"

  # The way through: a grant holds until its expiry or until its process is gone (ww3d/playbook#531).
  gr 'grant-kill grants a copy of a program under a clone' 0 "clone: " --pid "$g_copy" --start "$s_copy" --session req1 "${gca[@]}"
  check_contains 'grant-kill shows the program before it writes' "bash$g_ext" "$gr_out"
  check_contains 'grant-kill shows the parents' 'parents: ' "$gr_out"
  present_file 'the grant file is there' "$gd/grants/$g_copy-$s_copy-req1.json"
  journal_has 'the grant is a journal line' ".action == \"grant\" and .pid == \"$g_copy\" and .granter.session == \"orch\""
  gr 'a second grant does not overwrite the first' 1 'stands already' --pid "$g_copy" --start "$s_copy" --session req1 "${gca[@]}"
  gkv 'another session finds no grant of its own'    deny  req2 "Stop-Process -Id $g_copy" 'the grant is for another session'
  journal_has 'the failed check is a journal line'   ".action == \"reject\" and .session == \"req2\""
  gkv 'with the grant the ending passes'             allow req1 "Stop-Process -Id $g_copy"
  present_file 'a pass leaves the grant in grants/'  "$gd/grants/$g_copy-$s_copy-req1.json"
  journal_has 'the use is a journal line'            ".action == \"use\" and .pid == \"$g_copy\" and .requester.session == \"req1\""
  # The first pass stands for a call another hook denied: the process still runs, so the grant still holds.
  gkv 'the same grant passes a second call while the process runs' allow req1 "Stop-Process -Id $g_copy"
  g_uses="$(jq -c "select(.action == \"use\" and .pid == \"$g_copy\")" "$gd/journal.jsonl" | grep -c .)"
  expect 'every pass is a journal line' 2 "$g_uses"
  gkv 'with the grant, -ErrorAction Stop passes'     allow req1 "Stop-Process -Id $g_copy -ErrorAction Stop"
  # A target the guard cannot read keeps the call denied, yet the numbers beside it run through the grant check.
  gkv 'a word beside a granted number keeps the call denied' deny req1 "kill %1; Stop-Process -Id $g_copy" 'kill %1'
  check_not_contains 'the granted number is not denied' "stop-process $g_copy" "$gk_out"
  check_not_contains 'the granted number gets no grant command' "--pid $g_copy " "$gk_out"
  gkv 'a word beside a foreign number names its command' deny req2 "kill %1; Stop-Process -Id $g_copy" \
    "--pid $g_copy --start $s_copy --session req2"
  gk_now=$((gnow + 601)) gkv 'an expired grant passes nothing' deny req1 "Stop-Process -Id $g_copy" 'its grant expired'
  absent_file 'an expired grant left grants/'        "$gd/grants/$g_copy-$s_copy-req1.json"
  journal_has 'the expiry is a journal line'         ".action == \"expire\" and .pid == \"$g_copy\" and .why == \"expired\""
  gkv 'after the expiry the call stays denied'       deny  req1 "Stop-Process -Id $g_copy" 'its grant expired'
  check_not_contains 'no grant is used already'      'used already' "$gk_out"
  # A grant for an earlier start of the same number is no grant for this one, and its process is gone.
  rm -rf "$gd/used"
  gr 'grant again for the next case' 0 '' --pid "$g_copy" --start "$s_copy" --session req1 "${gca[@]}"
  mv "$gd/grants/$g_copy-$s_copy-req1.json" "$gd/grants/$g_copy-$((s_copy - 1))-req1.json"
  gkv 'a grant for another start passes nothing'     deny  req1 "Stop-Process -Id $g_copy" 'another start of this number'
  absent_file 'the grant of the earlier start left grants/' "$gd/grants/$g_copy-$((s_copy - 1))-req1.json"
  journal_has 'its move is a journal line'           ".action == \"expire\" and .pid == \"$g_copy\" and .why == \"gone\""
  rm -rf "$gd"

  # The start in the forms PowerShell prints it: ISO 8601 with seven decimals, with Z or with an offset. Both
  # name the same millisecond as the denial's number, the grant file carries that number.
  # On Linux the start is clock ticks since boot: an ISO start is refused, naming the number of the denial.
  if [ -r "/proc/$$/winpid" ]; then
    s_sec=$((s_copy / 1000)); s_ms="$(printf '%03d' $((s_copy % 1000)))"
    s_iso_z="$(date -u -d "@$s_sec" +%Y-%m-%dT%H:%M:%S).${s_ms}0000Z"
    s_iso_off="$(date -d "@$s_sec" +%Y-%m-%dT%H:%M:%S).${s_ms}0000$(date -d "@$s_sec" +%:z)"
    gr 'an ISO start with seven decimals and Z grants' 0 'granted' --pid "$g_copy" --start "$s_iso_z" --session req1 "${gca[@]}"
    present_file 'the grant file of the ISO start carries the milliseconds' "$gd/grants/$g_copy-$s_copy-req1.json"
    rm -rf "$gd"
    gr 'an ISO start with an offset grants' 0 'granted' --pid "$g_copy" --start "$s_iso_off" --session req1 "${gca[@]}"
    present_file 'the grant file of the offset start carries the milliseconds' "$gd/grants/$g_copy-$s_copy-req1.json"
    rm -rf "$gd"
    gr 'an ISO start of another millisecond is refused' 1 'the number was reused' --pid "$g_copy" \
      --start "$(date -u -d "@$((s_sec + 5))" +%Y-%m-%dT%H:%M:%S).${s_ms}0000Z" --session req1 "${gca[@]}"
    gr 'an unreadable start names the format' 2 'Unix milliseconds' --pid "$g_copy" --start yesterday --session req1 "${gca[@]}"
    gr 'a start in a local format names the command with the pid' 2 "Get-Process -Id $g_copy)" --pid "$g_copy" --start '19.11.2026 22:33:00' \
      --session req1 "${gca[@]}"
  else
    gr 'an ISO start is refused on Linux and names the ticks' 2 'clock ticks since boot' --pid "$g_copy" --start 2026-11-20T10:00:00.1234567Z \
      --session req1 "${gca[@]}"
  fi
  rm -rf "$gd"

  # A grant whose process ended moves to used/ the next time guard-kill sees it.
  probe g_end "$gclones/c1/bin/bash$g_ext" -c "$g_say2"
  g_end_fd="${g_fds[-1]}"; g_end_msys="${g_end#* }"; g_end="${g_end%% *}"
  s_end="$(start_of "$g_end")"
  gr 'grant a probe that will end' 0 'clone: ' --pid "$g_end" --start "$s_end" --session req1 "${gca[@]}"
  kill "$g_end_msys"; cat <&"$g_end_fd" >/dev/null # its own child; the pipe closes once it is gone
  gkv 'the ending of a gone process passes'          allow req1 "Stop-Process -Id $g_end"
  absent_file 'the grant of a gone process left grants/' "$gd/grants/$g_end-$s_end-req1.json"
  journal_has 'the move is a journal line naming why' ".action == \"expire\" and .pid == \"$g_end\" and .why == \"gone\""
  # grant-kill moves a grant whose process is gone as well.
  mkdir -p "$gd/grants"; printf '{"expires": %s}\n' "$((gnow + 600))" >"$gd/grants/999999999-1-req1.json"
  gr 'grant-kill: a process that no longer runs' 1 'no longer runs' --pid 999999999 --start 1 --session req1 "${gca[@]}"
  absent_file 'grant-kill moves the grant of a gone process' "$gd/grants/999999999-1-req1.json"
  rm -rf "$gd"
  # Self-grant, both ways.
  gkv 'calling grant-kill with the own session id is denied' deny req1 \
    "bash .claude/hooks/lib/grant-kill.sh --pid 5 --start 1 --session req1 --repo x --clones y --reason z" 'never grants'
  gkv 'calling grant-kill with the session variable is denied' deny req1 \
    'bash .claude/hooks/lib/grant-kill.sh --pid 5 --start 1 --session "$CLAUDE_CODE_SESSION_ID" --repo x --clones y --reason z' 'never grants'
  gkv 'calling grant-kill for another session passes' allow req1 \
    "bash .claude/hooks/lib/grant-kill.sh --pid 5 --start 1 --session req2 --repo x --clones y --reason z"
  gkv 'a session id that only starts the same passes' allow req1 \
    "bash .claude/hooks/lib/grant-kill.sh --pid 5 --start 1 --session req10 --repo x --clones y --reason z"
  gr_me=req1 gr 'grant-kill refuses the own session' 1 'never grants an ending to itself' \
    --pid "$g_copy" --start "$s_copy" --session req1 "${gca[@]}"
  journal_has 'a refusal is a journal line' '.action == "refuse" and .requester.session == "req1"'
  gr_me='' gr 'grant-kill runs inside a session only' 1 'CLAUDE_CODE_SESSION_ID is empty' \
    --pid "$g_copy" --start "$s_copy" --session req1 "${gca[@]}"

  g_end_probes
  expect 'no probe of the section is left after it' 0 "$g_left"
else
  printf '  skip %-52s %s\n' 'grants' 'no /proc on this platform'
fi

echo "== guard-kill.sh: fail-open and cost =="
out="$(printf 'not json at all kill 5' | bash "$guard" 2>&1)"; rc=$?
if [ "$rc" = 0 ] && [ -z "$out" ]; then ok 'junk payload: allow, rc=0' 'rc=0'; else bad 'junk payload' "rc=$rc $out" 'rc=0'; fi
# A trace file that cannot be written must not cost the verdict an exit code or a line on stderr.
errf="$fix/guard-trace.err"
out="$(printf '%s' "$(kill_event Bash 'kill 1234')" | GUARD_KILL_TRACE="$fix/no-such-dir/trace" bash "$guard" 2>"$errf")"; rc=$?
if [ "$rc" = 0 ] && [ ! -s "$errf" ] && has_text '"permissionDecision":"deny"' "$out"; then
  ok 'an unwritable GUARD_KILL_TRACE: verdict intact, rc=0, no stderr' 'rc=0'
else bad 'an unwritable GUARD_KILL_TRACE' "rc=$rc err=$(cat "$errf") out=$out" 'rc=0, no stderr, deny'; fi
printf '#!/usr/bin/env bash\nexit 127\n' > "$stub/jq"; chmod +x "$stub/jq"
out="$(printf '%s' "$(kill_event Bash 'killall node')" | PARITY_NO_COUNTERPART=1 PATH="$stub:$PATH" bash "$guard" 2>&1)"; rc=$?
if [ "$rc" = 0 ] && ! has_text deny "$out"; then ok 'without jq: allow, rc=0' 'rc=0'; else bad 'without jq' "rc=$rc $out" 'rc=0'; fi
# A failing jq while building the answer must not turn into a blocking exit code.
cat > "$stub/jq" <<STUB
#!/usr/bin/env bash
for a in "\$@"; do [ "\$a" = "-cn" ] && exit 2; done
exec "$real_jq" "\$@"
STUB
out="$(printf '%s' "$(kill_event Bash 'killall node')" | PARITY_NO_COUNTERPART=1 PATH="$stub:$PATH" bash "$guard" 2>&1)"; rc=$?
if [ "$rc" = 0 ]; then ok 'answer-building jq failure still exits 0' 'rc=0'; else bad 'answer-building jq failure' "rc=$rc" 'rc=0'; fi
rm -f "$stub/jq"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "jq" >> "%s"\nexec "%s" "$@"\n' "$calls" "$(command -v jq)" > "$stub/jq"
chmod +x "$stub/jq"
: > "$calls"
printf '%s' "$(kill_event Bash 'git log --oneline -5')" | PATH="$stub:$PATH" bash "$guard"
printf '%s' "$(kill_event Bash 'ls .claude/skills')" | PATH="$stub:$PATH" bash "$guard"
if [ ! -s "$calls" ]; then ok 'a call without a verb starts no jq' 'none'; else bad 'a call without a verb' "$(tr '\n' ' ' < "$calls")" 'none'; fi
rm -f "$stub/jq"

finish
