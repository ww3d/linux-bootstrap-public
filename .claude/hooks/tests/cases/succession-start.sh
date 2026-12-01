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
expect 'again: the hook says nothing' '' "$out"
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

finish
