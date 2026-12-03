#!/usr/bin/env bash
# Hook suite section: session-state.sh save - the compaction boundary, the whole-text match, an odd line and the time
# limits of fetch and channel (ww3d/playbook#487).
# Run alone: bash .claude/hooks/tests/cases/session-state-save-boundary.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../session-state-save-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../session-state-save-setup.sh"

# The last compaction boundary of the main thread: nothing before it is read again, with or without a cursor.
tx15="$fix/ss15.jsonl"; fresh
{ human 'Bitte vor der Verdichtung den Bericht schicken.'; boundary
  for ((i = 1; i <= 20; i++)); do said "Schritt $i laeuft."; done; human 'Bitte nach der Verdichtung die Tabelle pruefen.'; } > "$tx15"
SS_SESSION=ss15 save --transcript "$tx15"
check_contains 'boundary: without a cursor it starts after the last boundary and says so' 'no cursor: after the compaction boundary L2' "$out"
check_not_contains 'boundary: what stands before it is not listed again' 'vor der Verdichtung' "$(SS_SESSION=ss15 list)"
check_contains 'boundary: what follows it is listed' 'human: Bitte nach der Verdichtung die Tabelle pruefen.' "$(SS_SESSION=ss15 list)"
jq -n --arg t "$tx15" '{cursor: {transcript: $t, line: 1, uuid: ""}}' > "$proj/.agent/state/ss15.json"
SS_SESSION=ss15 save --transcript "$tx15"
check_contains 'boundary: a cursor before it gives way to the boundary' 'cursor: after the compaction boundary L2' "$out"
jq -n --arg t "$tx15" '{cursor: {transcript: $t, line: 5, uuid: ""}}' > "$proj/.agent/state/ss15.json"
SS_SESSION=ss15 save --transcript "$tx15"
check_contains 'boundary: a cursor after it holds' 'uuid not found, after L5 by line number' "$out"
rm -f "$proj/.agent/state/ss15.json"
fresh; { human 'Bitte den alten Stand behalten.'; line '"type":"system","subtype":"compact_boundary","isSidechain":true'
  for ((i = 1; i <= 20; i++)); do said "Schritt $i laeuft."; done; } > "$fix/ss16.jsonl"
SS_SESSION=ss16 save --transcript "$fix/ss16.jsonl"
check_contains "boundary: a helper's boundary does not count" 'no cursor: from line 1' "$out"
fresh; { human 'Bitte den letzten Stand behalten.'; boundary; said 'Die Verdichtung laeuft gerade.'; } > "$fix/ss17.jsonl"
SS_SESSION=ss17 save --transcript "$fix/ss17.jsonl"
check_contains 'boundary: one in the last 20 lines does not count' 'no cursor: from line 1' "$out"
# The restore of that compaction still has an open box: a second compaction came before it was worked off. The open box
# holds nothing back (ww3d/playbook#750): it stands with its key in a list, so the start is the cursor, after a
# compaction the boundary behind it.
ss_rf="$proj/.agent/state/ss15-restore.md"
printf '# Restore\n\n## History without a carrier\n\nSince the cursor: no cursor: from line 1.\n\n- [ ] L1 human: x\n' > "$ss_rf"
SS_SESSION=ss15 save --transcript "$tx15"
check_contains 'boundary: an open box in the last restore keeps no start of its own, the boundary counts' 'no cursor: after the compaction boundary L2' "$out"
check_not_contains 'boundary: what stands before the boundary is not listed again for that restore' 'vor der Verdichtung' "$(SS_SESSION=ss15 list)"
printf '# Restore\n\n## History without a carrier\n\nSince the cursor: no cursor: after the compaction boundary L2.\n\n- [ ] L3 human: x\n' > "$ss_rf"
jq -n --arg t "$tx15" '{cursor: {transcript: $t, line: 5, uuid: ""}}' > "$proj/.agent/state/ss15.json"
SS_SESSION=ss15 save --transcript "$tx15"
check_contains "boundary: a later cursor holds, an open box of that restore does not take it back" 'uuid not found, after L5 by line number' "$out"
check_not_contains "boundary: no start from the last restore's boundary" 'where the last restore began' "$out"
# A third compaction before that restore was worked off: the cursor of the last save holds, not the start it carried.
printf '# Restore\n\n## History without a carrier\n\nSince the cursor: cursor: from L3, where the last restore began (1 open boxes).\n\n- [ ] L3 human: x\n' > "$ss_rf"
SS_SESSION=ss15 save --transcript "$tx15"
check_contains 'boundary: a third compaction keeps the cursor of the last save' "cursor: after L$(($(wc -l < "$tx15"))) " "$out"
check_not_contains 'boundary: a third compaction takes no start that restore carried' 'where the last restore began' "$out"
rm -f "$proj/.agent/state/ss15.json"
printf '# Restore\n\n## History without a carrier\n\nSince the cursor: no cursor: from line 1.\n\n- [x] L1 human: x -> #1\n' > "$ss_rf"
SS_SESSION=ss15 save --transcript "$tx15"
check_contains 'boundary: a restore worked off lets the boundary count' 'no cursor: after the compaction boundary L2' "$out"
rm -f "$ss_rf"

# A long candidate is held only as a whole inside one carrier line, never by most of its words (ww3d/playbook#750).
# A session of its own: the open boxes of ss15 above would walk into its list.
tx15="$fix/ss15.jsonl"; fresh; human 'Eins zwei drei vier fuenf sechs sieben acht neun zehn elf zwoelf' > "$tx15"
body ww3d_playbook_15 '- Eins zwei drei vier fuenf sechs sieben acht neun zehn elf zwoelf, sagt er.'
SS_SESSION=ss15a save --carrier ww3d/playbook#15 --transcript "$tx15"
expect 'match: the whole 12-word sentence inside one line holds it' 0 "$(SS_SESSION=ss15a list | grep -c 'Eins zwei')"
body ww3d_playbook_15 'Eins zwei drei vier fuenf sechs sieben acht neun'
SS_SESSION=ss15b save --carrier ww3d/playbook#15 --transcript "$tx15"
expect 'match: nine of its twelve words do not' 1 "$(SS_SESSION=ss15b list | grep -c 'Eins zwei')"

# A line of a shape no branch expects is skipped, the lines after it still count.
tx16="$fix/ss16.jsonl"; fresh
{
  printf '{"uuid":"00000001-aaaa-4bbb-8ccc-dddddddddddd","timestamp":1731400000,"type":"user","message":{"role":"user","content":[{"type":"tool_result","content":"x"}]}}\n'
  tx_n=1; human 'Nach der seltsamen Zeile: bitte weiter.'
} > "$tx16"
SS_SESSION=ss16 save --transcript "$tx16"
expect 'odd line: save still lists, exit 0' 0 "$rc"
check_contains 'odd line: the human line after it is a box' 'L2 2026-11-12T1002Z human: Nach der seltsamen Zeile' "$(SS_SESSION=ss16 list)"

# A hanging fetch or channel ends at its time limit: a timeout stand-in that answers 124. The bound of the whole save
# (timeout -v) runs as itself.
mkdir -p "$fix/ss-tobin"
# shellcheck disable=SC2016 # the text of the stand-in script, expanded when it runs
printf '#!/usr/bin/env bash\n[ "$1" != -v ] || exec %q "$@"\nexit 124\n' "$(command -v timeout)" > "$fix/ss-tobin/timeout"
chmod +x "$fix/ss-tobin/timeout"
out="$(cd "$proj" && PATH="$fix/ss-tobin:$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
  PLAYBOOK_CARRIER_TEXT_CMD="true" CLAUDE_CODE_SESSION_ID=ss18 bash "$ss" save --transcript "$tx15" 2>&1)"; rc=$?
check_contains 'timeout: the channel is named as timed out' 'PLAYBOOK_CARRIER_TEXT_CMD timed out' "$out"
out="$(cd "$proj" && PATH="$fix/ss-tobin:$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
  CLAUDE_CODE_SESSION_ID=ss18 bash "$ss" save --carrier ww3d/playbook#15 --transcript "$tx15" 2>&1)"; rc=$?
expect 'timeout: a carrier fetch that timed out is exit 2' 2 "$rc"
check_contains 'timeout: it says the fetch timed out' 'gh timed out' "$out"

# 137 is what `timeout -k` ends with where it had to KILL: the same "timed out" as 124.
out="$(cd "$proj" && PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
  PLAYBOOK_CARRIER_TEXT_CMD="exit 137 #" CLAUDE_CODE_SESSION_ID=ss18 bash "$ss" save --transcript "$tx15" 2>&1)"
check_contains 'killed: the channel text is named as timed out' 'further channel: not checked (PLAYBOOK_CARRIER_TEXT_CMD timed out after 60 s)' "$out"

finish
