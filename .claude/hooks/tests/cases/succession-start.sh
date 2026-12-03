#!/usr/bin/env bash
# Hook suite section: every successor is locked until it has read its predecessor (ww3d/playbook#727) - the start
# hook reads .agent/succession.json (the starting tool names the predecessor) and writes the
# restore file, the lock and the marker cut=switch through session-state.sh restore --succession; the check line counts
# only where it names one of the predecessor's transcripts, in "## Hand-back" first.
# Run alone: bash .claude/hooks/tests/cases/succession-start.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../succession-start-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../succession-start-setup.sh"

echo "== restore-compact-state.sh at the start: the successor named by .agent/succession.json (ww3d/playbook#727) =="
# --- the file stands, the check line of the predecessor counts: restore file, lock, marker; free once read ---
su_file ww3d/demo#9 "$pt"; hand_back "$own_line"
out="$(su_start n1)"
f="$(rf n1)"
present_file 'start: the successor has its restore file' "$f"
check_contains 'start: the hook says so' 'Restore after the switch written' "$out"
check_contains 'head: the check line taken and its section' "Check line taken: \`$own_line\` (section \"Hand-back\" of ww3d/demo#9)" "$(cat "$(rfa n1)")"
check_contains 'history: from the cursor of the check line' 'Since the cursor: cursor: after L3' "$(hist_of n1)"
check_contains 'history: a sentence after the cursor is a box' 'human: Auch den Albatros pruefen.' "$(hist_of n1)"
expect 'lock: the restore file and chat.md' '1 1' "$(lk_need n1 compact.restore) $(lk_need n1 chat)"
expect 'lock: a tool call is held before the read' LOCK "$(lk_verdict n1 Bash)"
check_line 'marker: cut=switch' 'cut=switch' "$(cat "$cs_gate/n1-cut-pending" 2>/dev/null)"
check_line 'marker: the predecessor by its name' 'predecessor=dev-alt-1' "$(cat "$cs_gate/n1-cut-pending" 2>/dev/null)"
present_file 'start: the file is marked as read for this session' "$proj/.agent/state/n1-succession.done"
expect 'valve: after three denials in a turn the next turn locks again' 'PASS LOCK' "$(valve_turns n1)"
rm -f "$cs_gate/n1-compact-lock-denies"
lk_read n1 "$f" '' "$proj"; lk_read n1 "$proj/.agents/rules/chat.md" '' "$proj"
expect 'lock: free once both are read in full' PASS "$(lk_verdict n1 Bash)"

# --- a second start of the same session: the file is not read again, no lock ---
before="$(cksum < "$f")"
out="$(su_start n1)"
# Without rc the open entries of the lists are named, with the warning line (ww3d/playbook#750).
check_contains 'again: only the open entries rc cannot be asked for' 'Warning: rc open not available' "$out"
check_not_contains '  and no restore after the switch' 'succeeds the predecessor' "$out"
absent_file 'again: no lock' "$cs_gate/n1-compact-lock"
expect 'again: the restore file stays as it was' "$before" "$(cksum < "$f")"

# --- no file: no lock, nothing written ---
rm -f "$proj/.agent/succession.json"
out="$(su_start n2)"
expect 'no file: the hook says nothing' '' "$out"
absent_file 'no file: no lock' "$cs_gate/n2-compact-lock"
absent_file 'no file: no restore file' "$(rf n2)"

# --- a quoted check line of another session does not count: the read starts at the predecessor's bookmark ---
su_file ww3d/demo#9 "$pt"; hand_back "$foreign_line"
printf '{"cursor":{"transcript":"%s","line":4,"uuid":"00000004-aaaa-4bbb-8ccc-dddddddddddd"}}\n' "$pt" > "$pw/.agent/state/su-run-1.json"
su_start n3 > /dev/null
check_contains 'foreign line: it does not count, the head says why' 'No check line counts: none of the 1 at ww3d/demo#9 names a transcript of the predecessor (su-run-1)' "$(cat "$(rfa n3)")"
check_contains 'foreign line: the read starts at the bookmark' "bookmark $pw/.agent/state/su-run-1.json: cursor: after L4" "$(hist_of n3)"
check_not_contains 'foreign line: a sentence before the bookmark is no box' 'Albatros' "$(hist_of n3)"
check_contains 'foreign line: a sentence after the bookmark is a box' 'Kormoranflug-Bericht' "$(hist_of n3)"
check_line 'foreign line: the marker says not saved' 'saved=false' "$(cat "$cs_gate/n3-cut-pending" 2>/dev/null)"

# --- the predecessor's own line outside "## Hand-back" counts ---
body ww3d_demo_9 "## Open points

- [ ] Stand: \`$own_line\`

## Hand-back

\`$foreign_line\`"
su_start n4 > /dev/null
check_contains "outside Hand-back: the predecessor's line counts, its section named" \
  "Check line taken: \`$own_line\` (section \"Open points\" of ww3d/demo#9)" "$(cat "$(rfa n4)")"
# The predecessor's state file holds the newer cursor (ww3d/playbook#750): the read starts there, not at the check line.
check_contains 'outside Hand-back: the read starts at the newer cursor of the state file' \
  "bookmark $pw/.agent/state/su-run-1.json: cursor: after L4" "$(hist_of n4)"
check_not_contains 'outside Hand-back: a sentence before that cursor is no box' 'Albatros' "$(hist_of n4)"
rm -f "$pw/.agent/state/su-run-1.json"
su_start n4c > /dev/null
check_contains 'outside Hand-back, no state file: the read starts at the cursor of the check line' 'Since the cursor: cursor: after L3' "$(hist_of n4c)"

# --- two lines of the predecessor: the one in "## Hand-back" wins over a later one elsewhere (no state file) ---
body ww3d_demo_9 "## Hand-back

\`$own_line\`

## Notes

\`${own_line/L3 00000003/L5 00000005}\`"
su_start n4b > /dev/null
check_contains 'both: the line in Hand-back is taken' "(section \"Hand-back\" of ww3d/demo#9)" "$(cat "$(rfa n4b)")"
check_contains 'both: the read starts at its cursor' 'Since the cursor: cursor: after L3' "$(hist_of n4b)"

# --- without the file the search stays as it was: "## Hand-back" first, whoever wrote the line ---
body ww3d_demo_9 "## Open points

- [ ] Stand: \`$own_line\`

## Hand-back

\`$foreign_line\`"
fresh; said 'Ich lese.' > "$fix/su-own-n5.jsonl"
env PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CONFIG_DIR="$cfg" \
  "$BASH" "$ss" restore --from ww3d/demo#9 --session n5 --transcript "$fix/su-own-n5.jsonl" > /dev/null 2>&1
check_contains 'no file: the line in Hand-back is taken as before' 'other-session.jsonl is not on this machine' "$(hist_of n5)"

# --- the full restore does not end in its time: the minimum file from the predecessor's newest list, never none ---
su_file ww3d/demo#9 "$pt"; hand_back "$own_line"
ml="$pw/.agent/state/ticks/su-run-1"; mkdir -p "$ml"
printf '{"boxes":[]}\n' > "$ml/cut-2.json"
printf '# List\n\n## The maintainer'\''s sentences since the cursor\n\n- [ ] K1 L2 2026-11-30T1000Z human: Den Graureiher zuerst.\n\n## Open entries\n\n- [ ] K2 L5 2026-11-30T1001Z promise: Ich pruefe den Kiebitz.\n' > "$ml/cut-2.md"
out="$(su_start m1 startup SessionStart '' RESTORE_SWITCH_FULL_S=0.01)"
f="$(rf m1)"
check_contains 'deadline: the hook says the minimum file stands' 'Restore after the switch: minimum file written, the full restore ended with exit 124' "$out"
check_not_contains 'deadline: never "not written"' 'not written' "$out"
check_contains 'deadline: the file is the minimum one' '# Restore after the switch (minimum)' "$(cat "$f" 2>/dev/null)"
check_contains 'deadline: the file says what is missing and how it comes' \
  'the history since then follows with bash .claude/hooks/session-state.sh restore --succession .agent/succession.json' "$(cat "$f" 2>/dev/null)"
check_contains 'deadline: the order of the succession file' 'Task: ww3d/demo#9' "$(cat "$f" 2>/dev/null)"
check_contains "deadline: the maintainer's sentence of the list" 'human: Den Graureiher zuerst.' "$(cat "$f" 2>/dev/null)"
check_contains 'deadline: the open box of the list' 'promise: Ich pruefe den Kiebitz.' "$(cat "$f" 2>/dev/null)"
check_contains 'deadline: the list named, to close its boxes there' "$ml/cut-2.md - close its boxes there" "$(cat "$f" 2>/dev/null)"
expect 'deadline: lock on the restore file and chat.md' '1 1' "$(lk_need m1 compact.restore) $(lk_need m1 chat)"
check_line 'deadline: the marker says the history is the minimum' 'history=minimum' "$(cat "$cs_gate/m1-cut-pending" 2>/dev/null)"
check_line 'deadline: .done notes the minimum' 'minimum=yes' "$(cat "$proj/.agent/state/m1-succession.done" 2>/dev/null)"
check_not_contains 'time enough: the full file, not the minimum' '(minimum)' "$(cat "$(rf n1)" 2>/dev/null)"

# --- the minimum file without a list of the predecessor: it says so, and still stands ---
rm -rf "$ml"
out="$(su_start m2 startup SessionStart '' RESTORE_SWITCH_FULL_S=0.01)"
check_contains 'no list: the minimum file stands' 'minimum file written' "$out"
check_contains 'no list: it names where none was' "_no list under $pw/.agent/state/ticks/su-run-1_" "$(cat "$(rf m2)" 2>/dev/null)"
expect 'minimum: --minimum without --succession is refused' 2 \
  "$(CLAUDE_PROJECT_DIR="$proj" "$BASH" "$ss" restore --minimum x --session m3 > /dev/null 2>&1; echo $?)"
# Neither file can be written: the hook names both exits and the commands, never a silent start.
printf '{"v":9}\n' > "$proj/.agent/succession.json"
out="$(su_start m4)"
check_contains 'neither: the hook names the exit of the full restore and of the minimum file' \
  'Restore after the switch not written (the full restore ended with exit 2 after' "$out"
check_contains '  and the exit of the minimum file' 'the minimum file: exit 2)' "$out"
# The minimum file cannot be put in place (an open file under Windows): the hook says so, with both exits.
su_file ww3d/demo#9 "$pt"
stub="$fix/su-stub-mv"; mkdir -p "$stub"
cat > "$stub/mv" <<STUB
#!/usr/bin/env bash
case "\$*" in *-restore.md.tmp*) exit 1 ;; esac
exec "$(command -v mv)" "\$@"
STUB
chmod +x "$stub/mv"
fresh; said 'Ich lese den Stand ein.' > "$fix/su-own-m5.jsonl"
out="$(su_event m5 startup | env RESTORE_SWITCH_FULL_S=0.01 PATH="$stub:$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" \
  CLAUDE_PROJECT_DIR="$proj" CLAUDE_CONFIG_DIR="$cfg" "$BASH" "$restore_cs" 2>&1)"
check_contains 'open file: the hook says neither file was written' 'Restore after the switch not written (the full restore ended with exit 124' "$out"
check_contains '  and why the minimum file is missing' 'cannot put ' "$out"
absent_file 'open file: no half file is left' "$(rf m5).tmp"
# 137, the KILL of `timeout -k`, is named as the time limit.
stub="$fix/su-stub-killed"; mkdir -p "$stub"
# shellcheck disable=SC2016 # the text of the stand-in script, expanded when it runs
printf '#!/usr/bin/env bash\n[ "$1 $3" != "-k 0.01" ] || exit 137\nexec %q "$@"\n' "$(command -v timeout)" > "$stub/timeout"; chmod +x "$stub/timeout"
out="$(su_event m6 startup | env RESTORE_SWITCH_FULL_S=0.01 PATH="$stub:$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" \
  CLAUDE_PROJECT_DIR="$proj" CLAUDE_CONFIG_DIR="$cfg" "$BASH" "$restore_cs" 2>&1)"
check_contains 'killed: the limit of the full restore is named' 'the full restore ended with exit 124 after' "$out"
check_contains '  with its limit' '(its limit of 0.01 s)' "$out"

finish
