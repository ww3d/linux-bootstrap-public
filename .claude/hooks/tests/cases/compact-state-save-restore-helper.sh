#!/usr/bin/env bash
# Hook suite section: save-compact-state.sh / restore-compact-state.sh, a helper's compaction, senders and start order
# Run alone: bash .claude/hooks/tests/cases/compact-state-save-restore-helper.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../compact-state-save-restore-setup.sh
. "$here/compact-state-save-restore-setup.sh"

# --- a helper's compaction: no file, no lock, the main thread's reads stay ---
hx() { rm -f "$cs_gate/$1-compaction-owner"; } # session -> a fresh owner log
owner() { tail -n 1 "$cs_gate/$1-compaction-owner" 2>/dev/null | cut -d' ' -f1-2; }
t1="$fix/cs-h1.jsonl"; fresh
{ human 'Pruef das bitte mit einem Helfer.'; call toolu_f1 Agent '{"description":"Pruefung","prompt":"x"}'; } > "$t1"
hx cs40; out="$(cs_restore cs40 "$t1" 2>&1)"; rc=$?
expect 'helper, a foreground call waits: rc 0, no output' '0:' "$rc:$out"
absent_file 'helper, a foreground call waits: no restore file' "$(cs_rfile cs40)"
absent_file 'helper, a foreground call waits: no lock' "$cs_gate/cs40-compact-lock"
expect 'helper, a foreground call waits: the owner log says why' 'helper signals=1' "$(owner cs40)"
: > "$cs_gate/cs40-read-main-pr"
printf '{"session_id":"cs40","transcript_path":"%s","hook_event_name":"SessionStart","source":"compact"}\n' "$t1" \
  | CLAUDE_PROJECT_DIR="$cs_proj" TMPDIR="$cs_tmp" bash "$readconfirm" >/dev/null 2>&1
present_file "helper: read-confirm.sh keeps the main thread's reads" "$cs_gate/cs40-read-main-pr"
out="$(save_event cs40 "$t1" "$cs_proj" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$cs_proj" bash "$save_cs" 2>&1)"; rc=$?
expect 'helper: save-compact-state.sh says nothing' '0:' "$rc:$out"
absent_file 'helper: save-compact-state.sh saves no rule list' "$cs_gate/cs40-compact-rules"
fresh
{ human 'Starte den Helfer im Hintergrund.'; call toolu_b1 Agent '{"description":"Pruefung","prompt":"x","run_in_background":true}'; } > "$fix/cs-h1bg.jsonl"
hx cs41; cs_restore cs41 "$fix/cs-h1bg.jsonl" >/dev/null 2>&1
present_file 'main, a background call does not wait: the restore file' "$(cs_rfile cs41)"
expect 'main, a background call does not wait: the owner log' 'main signals=' "$(owner cs41)"
# Signal 2: a boundary in a sub-agent's file; its time comes from the line, relative to now.
t2="$fix/cs-h2.jsonl"; fresh; { human 'Weiter.'; said 'Ich arbeite weiter am Export.'; } > "$t2"
mkdir -p "$fix/cs-h2/subagents"
sub_boundary() { # seconds ago -> the sub-agent file's newest line is a boundary of that age
  printf '{"type":"system","subtype":"compact_boundary","timestamp":"%s"}\n' \
    "$(date -u -d "-$1 seconds" +%Y-%m-%dT%H:%M:%S.000Z)" > "$fix/cs-h2/subagents/agent-a1.jsonl"
  touch -d "-$1 seconds" "$fix/cs-h2/subagents/agent-a1.jsonl" # the file is as old as its boundary (find window)
}
pc_save() { # session, [model of the payload] -> PreCompact through save-compact-state.sh, its output in global out
  local m=""
  [ -z "${2:-}" ] || m=",\"model\":\"$2\""
  out="$(save_event "$1" "$t2" "$cs_proj" | sed "s/}\$/$m}/" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$cs_proj" bash "$save_cs" 2>&1)"
}
# On SessionStart a helper's boundary stands before the hook: alone it marks the helper within 10 s.
sub_boundary 1; hx cs42; : > "$cs_gate/cs42-read-main-pr"
out="$(cs_restore cs42 "$t2" "$PATH" "$cs_proj" claude-opus-5-5 2>&1)"; rc=$?
expect 'start, a helper boundary 1 s before, same model: rc 0, no output' '0:' "$rc:$out"
absent_file 'start, a helper boundary 1 s before, same model: no restore file' "$(cs_rfile cs42)"
absent_file 'start, a helper boundary 1 s before, same model: no lock' "$cs_gate/cs42-compact-lock"
expect 'start, a helper boundary 1 s before, same model: the owner log' 'helper signals=2' "$(owner cs42)"
restore_event cs42 "$t2" claude-opus-5-5 | CLAUDE_PROJECT_DIR="$cs_proj" TMPDIR="$cs_tmp" bash "$readconfirm" >/dev/null 2>&1
present_file 'start, a helper boundary 1 s before, same model: the read marks stay' "$cs_gate/cs42-read-main-pr"
# The main thread's own compaction: its boundary comes only after the hook, no sub-agent boundary stands.
rm -f "$fix/cs-h2/subagents/agent-a1.jsonl"; hx cs43; : > "$cs_gate/cs43-read-main-pr"
cs_restore cs43 "$t2" "$PATH" "$cs_proj" claude-opus-5-5 >/dev/null 2>&1
present_file 'start, no helper boundary: the restore file' "$(cs_rfile cs43)"
present_file 'start, no helper boundary: the lock' "$cs_gate/cs43-compact-lock"
expect 'start, no helper boundary: the owner log' 'main signals=' "$(owner cs43)"
restore_event cs43 "$t2" claude-opus-5-5 | CLAUDE_PROJECT_DIR="$cs_proj" TMPDIR="$cs_tmp" bash "$readconfirm" >/dev/null 2>&1
absent_file 'start, no helper boundary: the read marks go' "$cs_gate/cs43-read-main-pr"
# A helper boundary 15 s old on SessionStart is outside the 10 s: the main thread's compaction.
sub_boundary 15; hx ch5
cs_restore ch5 "$t2" "$PATH" "$cs_proj" claude-opus-5-5 >/dev/null 2>&1
present_file 'start, a helper boundary 15 s old: the restore file' "$(cs_rfile ch5)"
present_file 'start, a helper boundary 15 s old: the lock' "$cs_gate/ch5-compact-lock"
expect 'start, a helper boundary 15 s old: the owner log' 'main signals=' "$(owner ch5)"
# PreCompact keeps 60 s and needs signals 2 and 3 together.
sub_boundary 30; hx ch6; pc_save ch6 claude-sonnet-5
expect 'precompact, boundary 30 s old and another model: says nothing' '' "$out"
absent_file 'precompact, boundary 30 s old and another model: no rule list' "$cs_gate/ch6-compact-rules"
check_contains 'precompact, boundary 30 s old and another model: both named' 'helper signals=2 3' "$(tail -n 1 "$cs_gate/ch6-compaction-owner" 2>/dev/null)"
hx ch7; pc_save ch7 claude-opus-5-5
present_file 'precompact, boundary 30 s old and the same model: the rule list' "$cs_gate/ch7-compact-rules"
expect 'precompact, boundary 30 s old and the same model: the owner log' 'main signals=2' "$(owner ch7)"
sub_boundary 90; hx ch8; pc_save ch8 claude-sonnet-5
present_file 'precompact, boundary 90 s old and another model: the rule list' "$cs_gate/ch8-compact-rules"
expect 'precompact, boundary 90 s old and another model: the owner log' 'main signals=3' "$(owner ch8)"
# The window edges: 10 s on SessionStart, 60 s on PreCompact, 2 s either side (1 s is the clock's own step).
sub_boundary 8; hx ch9; cs_restore ch9 "$t2" "$PATH" "$cs_proj" claude-opus-5-5 >/dev/null 2>&1
expect 'start, a helper boundary 8 s old: helper' 'helper signals=2' "$(owner ch9)"
absent_file 'start, a helper boundary 8 s old: no restore file' "$(cs_rfile ch9)"
sub_boundary 12; hx ch10; cs_restore ch10 "$t2" "$PATH" "$cs_proj" claude-opus-5-5 >/dev/null 2>&1
expect 'start, a helper boundary 12 s old: main' 'main signals=' "$(owner ch10)"
present_file 'start, a helper boundary 12 s old: the restore file' "$(cs_rfile ch10)"
sub_boundary 58; hx ch11; pc_save ch11 claude-sonnet-5
expect 'precompact, boundary 58 s old and another model: helper' 'helper signals=2' "$(owner ch11)"
sub_boundary 62; hx ch12; pc_save ch12 claude-sonnet-5
expect 'precompact, boundary 62 s old and another model: main' 'main signals=3' "$(owner ch12)"
# Signal 1 for a waiting Task call, not only Agent.
t3="$fix/cs-h3.jsonl"; fresh
{ human 'Pruef das bitte.'; call toolu_t1 Task '{"description":"Pruefung","prompt":"x"}'; } > "$t3"
hx ch13; out="$(cs_restore ch13 "$t3" 2>&1)"
expect 'helper, a foreground Task call waits: the owner log' 'helper signals=1' "$(owner ch13)"
absent_file 'helper, a foreground Task call waits: no restore file' "$(cs_rfile ch13)"
expect 'helper, a foreground Task call waits: no output' '' "$out"

# Senders without a name in the origin: from the delivery head, else from the first word.
fresh
{
  js '[rc · from Fischadler · msg_01AbC9 · 2026-11-12T1001Z] Bitte den Export Rotmilan pruefen.'
  line "\"type\":\"user\",\"origin\":{\"kind\":\"peer\",\"from\":\"unknown\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  js 'Seeadler: Der Export Rotmilan ist durch.'
  line "\"type\":\"user\",\"origin\":{\"kind\":\"peer\",\"from\":\"unknown\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
} > "$fix/cs-senders.jsonl"
cs_restore cs50 "$fix/cs-senders.jsonl" >/dev/null 2>&1
ms="$(cs_sect 'Messages of other sessions since the cursor' "$(cs_afile cs50)")"
check_line 'sender: read from the delivery head with its id' '### L1 2026-11-12T1001Z Fischadler' "$ms"
check_line 'sender: without a head, the first word' '### L2 2026-11-12T1002Z Seeadler' "$ms"

# Boxes count only in the history and the changed carriers: "- [ ]" lines quoted in a helper result are text.
fresh
{ said 'Ich melde den Stand Kormoranflug am Abend.'; agent toolu_q1 $'Befund:\n- [ ] x\n- [ ] x'; } > "$fix/cs-quoted.jsonl"
printf 'instructed=1\n' > "$cs_gate/cs51-compact-rules"  # the PreCompact hook ran to its end
out="$(cs_restore cs51 "$fix/cs-quoted.jsonl" 2>&1)"
f="$(cs_afile cs51)"
real="$({ cs_sect 'History without a carrier' "$f"; cs_sect 'Carriers changed since checked' "$f"; } | grep -c '^- \[ \]')"
check_contains 'quoted boxes: the helper result keeps them as text' '- [ ] x' "$(cs_sect 'Helper results since the cursor' "$f")"
# The promise is an own sentence without a duty (ww3d/playbook#750, decision 13): the hint counts the helper result.
check_contains 'quoted boxes: the hint counts only the real entries with a duty, the helper result' "bytes, 1 open entries)" "$out"
expect '  the same number as ticks.sh count' 1 "$(cs_count cs51)"
expect 'quoted boxes: two real boxes, the promise and the helper result, none for the quoted lines' 2 "$real"
expect 'quoted boxes: no quoted line as a box in the history' 0 "$(cs_sect 'History without a carrier' "$f" | grep -cxF -- '- [ ] x')"
# SessionStart with another model and an old boundary: signal 3 alone stays the main thread's.
printf '{"type":"system","subtype":"compact_boundary","timestamp":"2026-01-01T00:00:00.000Z"}\n' > "$fix/cs-h2/subagents/agent-a1.jsonl"
hx cs44; cs_restore cs44 "$t2" "$PATH" "$cs_proj" claude-sonnet-5 >/dev/null 2>&1
present_file 'main, signal 3 alone (an old sub-agent boundary): the restore file' "$(cs_rfile cs44)"
expect 'main, signal 3 alone: the owner log' 'main signals=3' "$(owner cs44)"
# Many old sub-agent files (ww3d/playbook#692): only files written in the window are looked at; same verdict.
for i in $(seq 1 60); do
  printf '{"type":"system","subtype":"compact_boundary","timestamp":"2026-01-01T00:00:00.000Z"}\n' > "$fix/cs-h2/subagents/agent-old$i.jsonl"
  touch -d '-1 hour' "$fix/cs-h2/subagents/agent-old$i.jsonl"
done
sub_boundary 1; hx cs45; cs_restore cs45 "$t2" "$PATH" "$cs_proj" claude-opus-5-5 >/dev/null 2>&1
expect 'start, a young boundary among 60 old files: the owner log' 'helper signals=2' "$(owner cs45)"
rm -f "$fix/cs-h2/subagents/agent-a1.jsonl"; hx cs46; cs_restore cs46 "$t2" "$PATH" "$cs_proj" claude-opus-5-5 >/dev/null 2>&1
expect 'start, only 60 old files: the owner log' 'main signals=' "$(owner cs46)"
rm -f "$fix/cs-h2/subagents"/agent-old*.jsonl

# The start order of the session (.agent/brief.md) stands in the list to read again after a compaction.
bp="$fix/cs-brief-proj"; mkdir -p "$bp/.agent" "$bp/.agents/rules"; printf 'Auftrag\n' > "$bp/.agent/brief.md"
fresh; human 'Bitte weiter.' > "$fix/cs-brief.jsonl"
cs_restore csb "$fix/cs-brief.jsonl" "$PATH" "$bp" >/dev/null 2>&1
rr="$(cs_sect 'Rule files to reread' "$(cs_rfile csb "$bp")")"
check_line 'brief: the start order is in the reread list' '- .agent/brief.md' "$rr"
check_contains 'brief: the list says to read it again now' 'The start order (.agent/brief.md)' "$rr"
check_contains 'brief: without a save the note of the missing save stays' 'no save found: the PreCompact hook did not run' "$rr"
cs_restore csn "$fix/cs-brief.jsonl" >/dev/null 2>&1
check_not_contains 'brief: no start order file, no line' 'brief.md' "$(cs_sect 'Rule files to reread' "$(cs_rfile csn)")"

finish
