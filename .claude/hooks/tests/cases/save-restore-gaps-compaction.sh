#!/usr/bin/env bash
# Hook suite section: the gaps of save and restore (ww3d/playbook#672) - the restore lock of /controller-mode and the
# compaction check.
# Run alone: bash .claude/hooks/tests/cases/save-restore-gaps-compaction.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text and commands as text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../save-restore-gaps-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save-restore-gaps-setup.sh"

echo "== /controller-mode: no step before the restore of the predecessor (ww3d/playbook#672) =="
new_world
gate_out() { # session, tool, tool_input json, [agent_id] -> the gate's output
  local a=""; [ -z "${4:-}" ] || a=",\"agent_id\":\"$4\""
  printf '{"session_id":"%s","transcript_path":"%s","cwd":"/tmp","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":%s%s}' \
    "$1" "$g/s1.jsonl" "$2" "$3" "$a" | TMPDIR="$g/tmp" CLAUDE_PROJECT_DIR="$g/proj" bash "$ruleread" 2>&1
}
locked() { case "$(gate_out "$@")" in *'reads its predecessor first'*) printf LOCK ;; *) printf PASS ;; esac; }
gate_out c1 Skill '{"skill":"controller-mode"}' > /dev/null
present_file 'lock: the Skill call /controller-mode leaves the marker' "$gate/c1-restore-owed"
expect 'lock: a Bash call before the restore is refused' LOCK "$(locked c1 Bash '{"command":"gh pr list"}')"
expect 'lock: an edit before the restore is refused' LOCK "$(locked c1 Edit '{"file_path":"x"}')"
expect 'lock: a sub-agent is free' PASS "$(locked c1 Bash '{"command":"gh pr list"}' agent-1)"
expect 'lock: the restore itself passes' PASS "$(locked c1 Bash '{"command":"bash .claude/hooks/session-state.sh restore --none \"Erststart\""}')"
expect 'lock: a restore chained with another command is refused' LOCK "$(locked c1 Bash '{"command":"bash .claude/hooks/session-state.sh restore --none x; rm -rf y"}')"
check_contains 'lock: the refusal names both ways' 'restore --none \"<reason>\"' "$(gate_out c1 Bash '{"command":"ls"}')"
printf 'predecessor: ctrl-pb-59 · carrier: o/r#1\n' > "$g/proj/.agent/brief.md"
check_contains 'lock: a start order with the predecessor gives the finished command' 'restore --from o/r#1 --predecessor ctrl-pb-59' "$(gate_out c1 Bash '{"command":"ls"}')"
rm -f "$g/proj/.agent/brief.md"
expect 'lock: a session without /controller-mode is free' PASS "$(locked c9 Bash '{"command":"gh pr list"}')"
printf '{"session_id":"c2","hook_event_name":"UserPromptExpansion","command_name":"controller-mode"}' \
  | TMPDIR="$g/tmp" CLAUDE_PROJECT_DIR="$g/proj" bash "$ruleread" > /dev/null 2>&1
present_file 'lock: a typed /controller-mode leaves the marker' "$gate/c2-restore-owed"
ss c1 restore --from 'o/r#1' --predecessor ctrl-pb-59
expect 'lock: restore --from writes, exit 0' 0 "$rc"
absent_file 'lock: restore --from lifts it' "$gate/c1-restore-owed"
gate_out c3 Skill '{"skill":"controller-mode"}' > /dev/null
ss c3 restore --from 'https://github.com/o/r/issues/1'
expect 'lock: --from takes the issue URL' 0 "$rc"
absent_file 'lock: the URL form lifts it too' "$gate/c3-restore-owed"
ss c2 restore --none ''
expect 'lock: --none without a reason, exit 1' 1 "$rc"
present_file 'lock: an empty reason keeps it' "$gate/c2-restore-owed"
ss c2 restore --none 'Erststart, der Sitz ist neu'
expect 'lock: --none with its reason, exit 0' 0 "$rc"
absent_file 'lock: --none lifts it' "$gate/c2-restore-owed"
use_csnojq
gate_out c4 Skill '{"skill":"controller-mode"}' > /dev/null
out="$(cd "$g/proj" && PATH="$csnojq" TMPDIR="$g/tmp" CLAUDE_PROJECT_DIR="$g/proj" CLAUDE_CODE_SESSION_ID=c4 \
  "$BASH" "$hooks/session-state.sh" restore --none 'Erststart' 2>&1)"; rc=$?
expect 'lock: --none without jq fails, exit 2' 2 "$rc"
absent_file 'lock: --none without jq lifts it all the same' "$gate/c4-restore-owed"
expect 'lock: after it a call passes' PASS "$(locked c4 Bash '{"command":"ls"}')"
# A temp folder without the gate folder yet (cleaned, the session's first step): the restore leaves its -restored all
# the same, so a later /controller-mode owes nothing (ww3d/playbook#764).
for w in "c5 --none Erststart" "c6 --from o/r#1"; do
  read -r s how arg <<< "$w"; rm -rf "$g/tmp-$s"; mkdir -p "$g/tmp-$s"
  (cd "$g/proj" && PATH="$g/bin:$PATH" TMPDIR="$g/tmp-$s" CLAUDE_PROJECT_DIR="$g/proj" CLAUDE_CODE_SESSION_ID="$s" \
    PLAYBOOK_CARRIER_TEXT_CMD="bash $g/channel.sh" "$BASH" "$hooks/session-state.sh" restore "$how" "$arg" > /dev/null 2>&1)
  present_file "lock: restore $how without a gate folder leaves -restored" "$g/tmp-$s/claude-rule-gate/$s-restored"
done
cut="$(grep '"session":"c2"' "$g/proj/.agent/state/cuts.jsonl" 2>/dev/null | tail -n 1)"
expect 'lock: --none stands in cuts.jsonl with its reason' 'no-predecessor|Erststart, der Sitz ist neu' \
  "$(printf '%s' "$cut" | jq -r '"\(.cut)|\(.reason)"' 2>/dev/null)"

echo "== restore after a compaction: did the instruction for the summary arrive (ww3d/playbook#672) =="
new_world
cl='checked: 2026-11-21T1000Z · cursor: x.jsonl L2 u2'
st() { jq -n --arg c "$cl" '{checkLine: $c}' > "$cs_proj/.agent/state/$1.json"; }
mkdir -p "$cs_proj/.agent/state"
fresh; { human 'Weiter.'; boundary; summary "Zusammenfassung. Check-Zeile: $cl. Schritt: Bau."; } > "$g/k-ok.jsonl"
fresh; { human 'Weiter.'; boundary; summary 'Zusammenfassung ohne die Zeile.'; } > "$g/k-miss.jsonl"
fresh; { human 'Weiter.'; boundary; } > "$g/k-none.jsonl"
hist() { cs_sect 'History without a carrier' "$(cs_afile "$1")"; }
st k1; cs_restore k1 "$g/k-ok.jsonl" > /dev/null 2>&1
check_contains 'compaction: no marker instructed=1 is a box' '- [ ] compaction instruction did not arrive (save-compact-state.sh did not finish' "$(hist k1)"
st k2; printf 'lines=3\ninstructed=1\n' > "$cs_gate/k2-compact-rules"; cs_restore k2 "$g/k-miss.jsonl" > /dev/null 2>&1
check_contains 'compaction: the check line missing in the summary is a box' 'the check line of the last save is not in the summary' "$(hist k2)"
st k3; printf 'lines=3\ninstructed=1\n' > "$cs_gate/k3-compact-rules"; cs_restore k3 "$g/k-ok.jsonl" > /dev/null 2>&1
check_not_contains 'compaction: marker and check line there, no box' 'compaction instruction' "$(hist k3)"
st k4; printf 'lines=3\ninstructed=1\n' > "$cs_gate/k4-compact-rules"; cs_restore k4 "$g/k-none.jsonl" > /dev/null 2>&1
check_contains 'compaction: no summary in the transcript is a line' 'compaction check: not checkable (no summary in the transcript' "$(hist k4)"
check_not_contains 'compaction: no summary, no box' 'compaction instruction' "$(hist k4)"
# An earlier compaction's summary before the save's cursor (L4) is not the summary of this one.
fresh; { human 'Weiter.'; boundary; summary "Alt. Check-Zeile: $cl."; said 'Gesichert.'; human 'Weiter.'; } > "$g/k-old.jsonl"
{ cat "$g/k-old.jsonl"; boundary; summary 'Neu, ohne die Zeile.'; } > "$g/k-oldmiss.jsonl"
fresh; { human 'Weiter.'; boundary; summary 'Alt.'; said 'Gesichert.'; human 'Weiter.'; boundary
  summary "Neu. Check-Zeile: $cl."; } > "$g/k-oldok.jsonl"
stc() { jq -n --arg c "$cl" '{checkLine: $c, cursor: {line: 4}}' > "$cs_proj/.agent/state/$1.json"
  printf 'lines=3\ninstructed=1\n' > "$cs_gate/$1-compact-rules"; }
stc k5; cs_restore k5 "$g/k-old.jsonl" > /dev/null 2>&1
check_contains 'compaction: only a summary before the cursor is not checkable' 'compaction check: not checkable' "$(hist k5)"
check_not_contains 'compaction: a summary before the cursor makes no box' 'compaction instruction' "$(hist k5)"
stc k6; cs_restore k6 "$g/k-oldmiss.jsonl" > /dev/null 2>&1
check_contains 'compaction: the new summary without the line is a box, the old one with it aside' \
  'the check line of the last save is not in the summary' "$(hist k6)"
stc k7; cs_restore k7 "$g/k-oldok.jsonl" > /dev/null 2>&1
check_not_contains 'compaction: the new summary with the line after an old one, no box' 'compaction instruction' "$(hist k7)"

finish
