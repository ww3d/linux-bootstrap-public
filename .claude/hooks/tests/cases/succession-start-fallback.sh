#!/usr/bin/env bash
# Hook suite section: a successor without a counting check line (ww3d/playbook#727) - the read starts at the
# predecessor's bookmark, else at line 1; its runs and an unreadable history; restore --none lifts the lock; /clear
# is a cut of its own (SessionEnd notes the session before it).
# Run alone: bash .claude/hooks/tests/cases/succession-start-fallback.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../succession-start-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../succession-start-setup.sh"

# --- no check line, no bookmark, no carrier: from line 1, the head says so; the read keeps its time limit ---
rm -f "$pw/.agent/state/su-run-1.json"
su_file 'label-without-carrier' "$pt"
su_start n6 > /dev/null
check_contains 'no carrier: the head says the task is no carrier' "No carrier: the task of the succession file \"label-without-carrier\" is no owner/repo#N" "$(cat "$(rfa n6)")"
check_contains 'no carrier: no check line counts' 'No check line counts: no carrier to read it from.' "$(cat "$(rfa n6)")"
check_contains 'no bookmark: from line 1, the line says so' 'no bookmark of the predecessor' "$(hist_of n6)"
check_contains 'no bookmark: a sentence of line 1 is a box' 'Seidenreiher' "$(hist_of n6)"
su_start n6b '' '' '' PLAYBOOK_RESTORE_READ_SECS=0.001 PLAYBOOK_RESTORE_TAIL_BYTES=400 > /dev/null
check_contains 'limit: a read over its time takes the last part, the line says so' 'the history before L' "$(hist_of n6b)"
check_not_contains 'limit: what lies before the last part is no box' 'Seidenreiher' "$(hist_of n6b)"

# --- two runs: from the bookmark in the first, the second read after it ---
printf '{"cursor":{"transcript":"%s","line":4,"uuid":"00000004-aaaa-4bbb-8ccc-dddddddddddd"}}\n' "$pt" > "$pw/.agent/state/su-run-1.json"
su_file ww3d/demo#9 "$pt" "$pt2"; hand_back "$foreign_line"
su_start n7 > /dev/null
check_contains 'runs: the second run is read after the first' 'Pelikan-Abgleich' "$(hist_of n7)"
check_contains 'runs: the line names both' 'its runs read as one' "$(hist_of n7)"
# The mark of the second run's last save with open boxes: its sentences are counted already (ww3d/playbook#727).
unexamined_of() { jq -r .ownUnexamined "$(sed -n 's/^List of this cut: \(.*\) - close its boxes there.*$/\1/p' "$(rf "$1")" \
  | tr -d '\r' | sed 's/md$/json/')" | tr -d '\r'; }
expect 'runs: without a mark the sentence of the second run counts' 1 "$(unexamined_of n7)"
mkdir -p "$pw/.agent/state/ticks/su-run-2"
jq -n --arg t "$pt2" '{transcript: $t, line: 2, uuid: "00000002-aaaa-4bbb-8ccc-dddddddddddd"}' \
  > "$pw/.agent/state/ticks/su-run-2/unexamined.json"
su_start n7b > /dev/null
expect "runs: what a run's mark covers is not counted again" 0 "$(unexamined_of n7b)"
rm -rf "$pw/.agent/state/ticks/su-run-2"

# --- no transcript readable: history unreadable, the report names predecessor-transcript ---
su_file ww3d/demo#9 "$fix/su-gone.jsonl"; hand_back "$foreign_line"
su_start n8 > /dev/null
check_line 'unreadable: the marker says so' 'history=unreadable' "$(cat "$cs_gate/n8-cut-pending" 2>/dev/null)"
check_contains 'unreadable: the history names the transcripts' "none of the predecessor's transcripts is readable" "$(hist_of n8)"

# --- restore --none lifts the lock of the switch; its reason stands in the report line ---
LK_INPUT='{"command":"bash .claude/hooks/session-state.sh restore --none \"stale file\""}' v="$(lk_verdict n8 Bash)"
expect 'none: a lone restore --none passes the lock' PASS "$v"
LK_INPUT='{"command":"bash .claude/hooks/session-state.sh restore --none \"x\" && rm -rf y"}' v="$(lk_verdict n8 Bash)"
expect 'none: chained to another command it is held' LOCK "$v"
env TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" "$BASH" "$ss" restore --none 'stale file' --session n8 \
  --transcript "$fix/su-own-n8.jsonl" > /dev/null 2>&1
expect 'none: exit 0' 0 "$?"
absent_file 'none: the lock is gone' "$cs_gate/n8-compact-lock"
absent_file 'none: the marker is gone' "$cs_gate/n8-cut-pending"
l="$(jq -c 'select(.session == "n8")' "$proj/.agent/state/cuts.jsonl" 2>/dev/null | tr -d '\r')"
expect 'none: one line, cut switch, the reason, predecessor-transcript not checked' '1 switch stale file true' \
  "$(grep -c . <<< "$l") $(jq -r '"\(.cut) \(.reason) \(.notChecked | index("predecessor-transcript") != null)"' <<< "$l" | tr -d '\r')"

# --- /clear: SessionEnd notes the session before it, the start after it reads that session's history ---
ct="$fix/su-own-c-old.jsonl"; fresh
{ human 'Bitte den Bericht Rohrdommel schreiben.'; said 'Gesichert.'; human 'Und den Austernfischer nicht vergessen.'; } > "$ct"
cs_state "$proj" c-old 2 2026-11-12T1002Z 2026-11-12T10:02:00Z
out="$(su_start c-old clear SessionEnd clear)"
expect 'clear: SessionEnd says nothing' '' "$out"
check_line 'clear: SessionEnd notes the session before it' 'session=c-old' "$(cat "$cs_gate/clear-from" 2>/dev/null)"
out="$(su_start c-new clear)"
f="$(rf c-new)"
present_file 'clear: the session after it has its restore file' "$f"
check_contains 'clear: the history from the cursor of the session before it' 'Austernfischer' "$(hist_of c-new)"
check_not_contains 'clear: a sentence before that cursor is no box' 'Rohrdommel' "$(hist_of c-new)"
check_line 'clear: the lock names its cut' 'cut=clear' "$(cat "$cs_gate/c-new-compact-lock" 2>/dev/null)"
check_not_contains 'clear: the lock carries no line count' 'from=' "$(cat "$cs_gate/c-new-compact-lock" 2>/dev/null)"
check_line 'clear: the marker cut=clear' 'cut=clear' "$(cat "$cs_gate/c-new-cut-pending" 2>/dev/null)"
check_line 'clear: the marker names the session before it' 'predecessor=c-old' "$(cat "$cs_gate/c-new-cut-pending" 2>/dev/null)"
absent_file 'clear: the note is used once' "$cs_gate/clear-from"
expect 'clear: held before the read' LOCK "$(lk_verdict c-new Bash)"
expect 'clear, valve: after three denials in a turn the next turn locks again' 'PASS LOCK' "$(valve_turns c-new)"
out="$(su_start c-lone clear SessionStart '' PLAYBOOK_CLEAR_WAIT_SECS=0)"
check_contains 'clear without a note: the restore says the session before it is not known' 'the session before /clear is not known' "$(cat "$(rfa c-lone)")"
present_file 'clear without a note: the lock stands all the same' "$cs_gate/c-lone-compact-lock"

# --- /clear, the start before the end: the start waits for the note; a note of another project is left lying ---
other_note() { printf 'session=x-other\ntranscript=/elsewhere/x-other.jsonl\nat=%s\n' "$(date +%s)" > "$cs_gate/clear-from"; }
other_note
su_start e-new clear SessionStart '' PLAYBOOK_CLEAR_WAIT_SECS=0 > /dev/null
check_contains 'clear: a note of another project is not taken' 'the session before /clear is not known' "$(cat "$(rfa e-new)")"
check_line 'clear: the note of another project stays' 'session=x-other' "$(cat "$cs_gate/clear-from" 2>/dev/null)"
dt="$fix/su-own-d-old.jsonl"; fresh
{ human 'Bitte die Liste Zwergtaucher abgleichen.'; said 'Gesichert.'; human 'Dann den Brachvogel melden.'; } > "$dt"
cs_state "$proj" d-old 2 2026-11-12T1002Z 2026-11-12T10:02:00Z
su_start d-new clear SessionStart '' PLAYBOOK_CLEAR_WAIT_SECS=60 > /dev/null &
d_pid=$!
su_start d-old clear SessionEnd clear > /dev/null
wait "$d_pid"
check_contains 'clear, the start before the end: the history of the session before it' 'Brachvogel' "$(hist_of d-new)"
check_line 'clear, the start before the end: the marker names the session before it' 'predecessor=d-old' \
  "$(cat "$cs_gate/d-new-cut-pending" 2>/dev/null)"

finish
