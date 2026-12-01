#!/usr/bin/env bash
# Hook suite section: save-compact-state.sh / restore-compact-state.sh, EINLESEN after a compaction
# Run alone: bash .claude/hooks/tests/cases/compact-state-save-restore.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../compact-state-save-restore-setup.sh
. "$here/compact-state-save-restore-setup.sh"

echo "== save-compact-state.sh / restore-compact-state.sh: EINLESEN after a compaction (ww3d/playbook#487) =="

# --- save-compact-state.sh: the rule files read before the compaction ---
for m in core.agents pr code; do : > "$cs_gate/cs1-read-main-$m"; done
: > "$cs_gate/cs1-read-agent-a1-docs"
out="$(cs_save cs1 "$fix/compact-state-part.jsonl" 2>&1)"; rc=$?
expect 'save: rc 0' 0 "$rc"; check_contains 'save: stdout is the instruction for the summary' 'Anweisung fuer die Zusammenfassung' "$out"
saved="$(cat "$cs_gate/cs1-compact-rules" 2>/dev/null)"
check_line 'save: the line count before the compaction' "lines=$(wc -l < "$fix/compact-state-part.jsonl" | tr -d ' ')" "$saved"
check_line 'save: AGENTS.md from core.agents' 'AGENTS.md' "$saved"
check_line 'save: a rule file from its trigger' '.agents/rules/pr.md' "$saved"
check_not_contains 'save: a sub-agent read is left out' 'docs.md' "$saved"
expect 'save: its last line, after the instruction, is instructed=1' 'instructed=1' "$(tail -n 1 <<< "$saved")"
# The lock's own marker and the gapless-read state name no rule file; a rule file read in parts still is one.
for m in compact.restore compact.restore.upto chat.upto chat; do : > "$cs_gate/cs25-read-main-$m"; done
cs_save cs25 "$fix/compact-state-part.jsonl" >/dev/null 2>&1
saved="$(cat "$cs_gate/cs25-compact-rules" 2>/dev/null)"
check_not_contains 'save: no lock marker as a rule file' 'compact.' "$saved"
check_not_contains 'save: no .upto state as a rule file' 'upto' "$saved"
check_line 'save: a rule file read in parts stays' '.agents/rules/chat.md' "$saved"
# read-confirm.sh deletes the read markers on a compact start; the saved list stays.
printf '%s\n' '{"session_id":"cs1","hook_event_name":"SessionStart","source":"compact"}' \
  | CLAUDE_PROJECT_DIR="$repo_root" TMPDIR="$cs_tmp" bash "$readconfirm" >/dev/null 2>&1
absent_file 'read-confirm.sh clears the read markers on compact' "$cs_gate/cs1-read-main-pr"
present_file 'the saved list survives that clear' "$cs_gate/cs1-compact-rules"
# A skill reference no file matches keeps its marker name.
: > "$cs_gate/cs15-read-main-skill-nosuch-skill-ref"
cs_save cs15 "$fix/compact-state-part.jsonl" >/dev/null 2>&1
check_contains 'save: an unresolved skill reference is kept' 'skill reference nosuch-skill-ref' "$(cat "$cs_gate/cs15-compact-rules" 2>/dev/null)"
out="$(cs_save cs8 "$fix/no-such-transcript.jsonl" 2>&1)"; rc=$?
expect 'save, missing transcript: rc 0' 0 "$rc"; check_contains 'save, missing transcript: the instruction still comes' 'Anweisung fuer die Zusammenfassung' "$out"
check_line 'save, missing transcript: the line count is 0' 'lines=0' "$(cat "$cs_gate/cs8-compact-rules" 2>/dev/null)"
out="$(printf 'not json at all' | TMPDIR="$cs_tmp" bash "$save_cs" 2>&1)"; rc=$?
expect 'garbage payload: save rc 0, no output' '0:' "$rc:$out"
js "$fix/compact-state.jsonl"
out="$(printf '{"session_id":"cs9x","transcript_path":%s,"cwd":"/"}\n' "$REPLY" | TMPDIR="$fix/cs-not-a-dir" bash "$save_cs" 2>&1)"; rc=$?
expect 'save, no folder to write to: rc 0, no output' '0:' "$rc:$out"

# --- restore without a save state: from line 1, eight sections, the hint, the lock ---
out="$(cs_restore cs1 "$fix/compact-state.jsonl" 2>&1)"; rc=$?
expect 'restore: rc 0' 0 "$rc"
f="$(cs_rfile cs1)"; fa="$(cs_afile cs1)"; body="$(cat "$fa" 2>/dev/null)"
ctx="$(printf '%s' "$out" | jq -r '.hookSpecificOutput.additionalContext' 2>/dev/null)"
msg="$(printf '%s' "$out" | jq -r '.systemMessage' 2>/dev/null)"
expect 'restore: the read file has its five sections in their order' "$cs_five" "$(cs_heads "$f")"
expect 'restore: the whole stand has the eight sections in their order' "$cs_eight" "$(cs_heads "$fa")"
n="$(wc -c < "$f" | tr -d ' ')"; k="$(cs_count cs1)"
check_contains 'restore: the visible line names file, bytes and open entries' "Restore written: " "$msg"
check_contains 'restore: the visible line counts bytes and open entries (ticks.sh count)' "($n bytes, $k open entries)" "$msg"
check_contains 'restore: the hint says to read the file in full' 'in full with the Read tool' "$ctx"
check_contains 'restore: the hint names the bytes and their limit' "($n bytes, at most 10,000; $k open entries)" "$ctx"
check_not_contains 'restore: the hint names no read parts' 'in parts' "$ctx"
check_contains 'restore: the hint names the whole stand beside it' 'cs1-restore-all.md' "$ctx"
check_contains 'restore: the hint names the file under .agent/state' 'cs1-restore.md' "$ctx"
check_not_contains 'restore: nothing blocks' '"decision"' "$out"
check_not_contains 'restore: no carriage return in the output' $'\r' "$out"
absent_file 'restore: the saved rule list is used once' "$cs_gate/cs1-compact-rules"
lock="$(cat "$cs_gate/cs1-compact-lock" 2>/dev/null)"
check_contains 'restore: the lock needs the restore file' 'need=compact.restore ' "$lock"
check_contains 'restore: the lock needs chat.md' 'need=chat ' "$lock"
expect 'restore: the lock has two needs' 2 "$(grep -c '^need=' "$cs_gate/cs1-compact-lock" 2>/dev/null)"
check_line 'restore: the lock ends at the transcript end' "to=$(wc -l < "$fix/compact-state.jsonl" | tr -d ' ')" "$lock"
check_line 'restore: the step is the last own text before the compaction' 'Step: Antwort drei.' "$body"
check_line 'restore: the skill line is the last skill call' 'Skill: skill dev-task org/repo#1' "$body"
check_line 'restore: the todos of the last TodoWrite' '- [in_progress] Hooks bauen' "$body"
check_line 'restore: a rule file read before is listed' '- .agents/rules/pr.md' "$body"
check_not_contains 'restore: a rule path that is no file in the project is left out' 'AGENTS.md' "$body"
check_contains 'restore: no save state reads from line 1' 'Since the cursor: no cursor: from line 1.' "$body"
check_contains 'restore: without carriers every candidate is a box' 'No carrier named at the last save (or no save)' "$body"
check_contains 'restore: without checkedAt the carriers are not checked' 'Not checked: no save with exit 0 in this session (no checkedAt).' "$body"
check_line 'restore: without the variable the further channel is not checked' 'further channel: not checked' "$body"
check_line 'restore: without the variable the tool additions are not checked' 'tool additions: not checked' "$body"
check_line "restore: the maintainer's sentence whole" '> Bitte pruefe Zebrafant und Quokkabaum genau.' \
  "$(cs_sect "The maintainer's sentences since the cursor" "$f")"
check_line "restore: the maintainer's sentence whole in the whole stand" '> Bitte pruefe Zebrafant und Quokkabaum genau.' \
  "$(cs_sect "The maintainer's sentences since the cursor" "$fa")"
check_not_contains 'restore: no section for own answers' '## Own' "$body"
check_not_contains 'restore: no section for the start order' 'Start order' "$body"
for x in "$f" "$fa"; do
  check_not_contains "restore: a ghp_ token is masked in ${x##*/}" 'ghp_ABCDEF' "$(cat "$x" 2>/dev/null)"
  check_not_contains "restore: an sk-ant- token is masked in ${x##*/}" 'sk-ant-api03-abc' "$(cat "$x" 2>/dev/null)"
  check_contains "restore: the mask is visible in ${x##*/}" 'ghp_[masked]' "$(cat "$x" 2>/dev/null)"
done

# Todos from TaskCreate/TaskUpdate; a deleted task is left out.
cs_restore cs3 "$fix/compact-state-tasks.jsonl" >/dev/null 2>&1
body="$(cat "$(cs_rfile cs3)" 2>/dev/null)"
check_line 'tasks: a completed task' '- [completed] #1 Erste Aufgabe' "$body"
check_line 'tasks: an open task' '- [pending] #2 Zweite Aufgabe' "$body"
check_not_contains 'tasks: a deleted task is left out' 'Dritte Aufgabe' "$body"
# The work step is the newest own text of the transcript: the main thread's boundary comes only after the hook, a
# boundary in the transcript belongs to an earlier compaction. A read receipt is no step.
cs_restore cs4 "$fix/compact-state-open-step.jsonl" >/dev/null 2>&1
check_line 'step: the newest own text' 'Step: Ich zaehle jetzt die Labels plan/* je Repo nach und melde den Stand.' \
  "$(cs_sect 'Step and todos' "$(cs_rfile cs4)")"
check_not_contains 'step: no line for an open own sentence' 'Open own sentence' "$(cat "$(cs_rfile cs4)" 2>/dev/null)"
cs_restore cs5 "$fix/compact-state-open-step-proven.jsonl" >/dev/null 2>&1
check_line 'step: a later own text wins' 'Step: Ich habe die Labels gezaehlt.' "$(cs_sect 'Step and todos' "$(cs_rfile cs5)")"
fresh
{ said 'Ich baue den Export Seidenreiher weiter.'; said '+ .agents/rules/pr.md 26.0.0 0c8c559 read (rule)'; } > "$fix/cs-receipt.jsonl"
cs_restore cs45 "$fix/cs-receipt.jsonl" >/dev/null 2>&1
check_line 'step: a read receipt as the newest text is skipped, the text before it is the step' \
  'Step: Ich baue den Export Seidenreiher weiter.' "$(cs_sect 'Step and todos' "$(cs_rfile cs45)")"
fresh; { said 'OLD STEP'; boundary; summary 'Summary.'; said 'NEW STEP'; } > "$fix/cs-oldbound.jsonl"
cs_restore cs49 "$fix/cs-oldbound.jsonl" >/dev/null 2>&1
st="$(cs_sect 'Step and todos' "$(cs_rfile cs49)")"
check_line 'step: a text after an earlier boundary is the step' 'Step: NEW STEP' "$st"
check_not_contains 'step: the text before an earlier boundary is not the step' 'OLD STEP' "$st"
fresh; { human 'Nur eine Frage Laubfrosch.'; boundary; } > "$fix/cs-notext.jsonl"
cs_restore cs46 "$fix/cs-notext.jsonl" >/dev/null 2>&1
check_line 'step: without an own text none is found' 'Step: none found' "$(cs_sect 'Step and todos' "$(cs_rfile cs46)")"
# The edges: a slash command after the skill call is the skill line; meta and sidechain lines are no input.
cs_restore cs17 "$fix/compact-state-edges.jsonl" >/dev/null 2>&1
f="$(cs_afile cs17)"; body="$(cat "$f" "$(cs_rfile cs17)" 2>/dev/null)"
check_line 'edges: a slash command after the skill call is the skill line' 'Skill: /review org/repo#3' "$(cs_sect 'Step and todos' "$f")"
check_not_contains 'edges: a meta line is no input' 'Lemurlicht' "$body"
check_not_contains 'edges: a sidechain input is left out' 'Marderhund' "$body"
check_contains 'edges: a <cross-session-message> is a message' 'Peer ohne Absender Tukan.' \
  "$(cs_sect 'Messages of other sessions since the cursor' "$f")"
# Built-in slash commands are neither the step nor an input.
cs_restore cs22 "$fix/compact-state-filtered.jsonl" >/dev/null 2>&1
check_line 'filtered: the skill call before /compact stays the skill line' 'Skill: skill dev-task org/repo#4' \
  "$(cs_sect 'Step and todos' "$(cs_rfile cs22)")"

finish
