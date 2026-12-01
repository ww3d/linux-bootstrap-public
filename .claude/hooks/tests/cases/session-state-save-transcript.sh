#!/usr/bin/env bash
# Hook suite section: session-state.sh save - which transcript lines are boxes, the cursor, the project root,
# CR LF and a repeated save (ww3d/playbook#487).
# Run alone: bash .claude/hooks/tests/cases/session-state-save-transcript.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../session-state-save-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../session-state-save-setup.sh"

# Side threads, local command output, the compaction summary, an async launch and a shell notice are no
# candidates; a message queued while a turn ran is; a message names its sender from the delivery line.
tx7="$fix/ss7.jsonl"; fresh
{
  js 'Ich baue im Seitenfaden etwas anderes.'; line "\"type\":\"assistant\",\"isSidechain\":true,\"message\":{\"role\":\"assistant\",\"content\":[{\"type\":\"text\",\"text\":$REPLY}]}"
  human '<local-command-stdout>Ich mache gar nichts</local-command-stdout>'
  js 'This session is being continued from a previous conversation. Ich baue weiter.'; line "\"type\":\"user\",\"isCompactSummary\":true,\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  line '"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_b","name":"Agent","input":{}}]}'
  line '"type":"user","toolUseResult":{"isAsync":true},"message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_b","content":"Async agent launched"}]}'
  js '<task-notification><summary>Background command "x" completed</summary></task-notification>'; line "\"type\":\"user\",\"origin\":{\"kind\":\"task-notification\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  js '<task-notification><summary>Agent "Pruefung" finished</summary><result>Der Helfer fand zwei tote Pfade.</result></task-notification>'; line "\"type\":\"user\",\"origin\":{\"kind\":\"task-notification\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  js $'[rc · from ctrl-y · msg_9 · working]\nBitte den Lauf neu starten.\n[rc-delivery: dlv_9]'
  line "\"type\":\"attachment\",\"attachment\":{\"type\":\"queued_command\",\"prompt\":$REPLY,\"origin\":{\"kind\":\"peer\",\"from\":\"unknown\"},\"isMeta\":true}"
  js $'Bitte pruefen.\n[rc-delivery: dlv_77]'; line "\"type\":\"user\",\"origin\":{\"kind\":\"human\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  js 'postbox: unread post for you.'; line "\"type\":\"user\",\"isMeta\":true,\"origin\":{\"kind\":\"peer\",\"from\":\"unknown\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  js $'This session is being continued from a previous conversation.\n[rc-delivery: dlv_5]'; line "\"type\":\"user\",\"isCompactSummary\":true,\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  line '"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_f","name":"Agent","input":{}}]}'
  line '"type":"user","toolUseResult":"Error: hook blocked the call","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_f","is_error":true,"content":"Error: hook blocked the call"}]}'
  line '"type":"assistant","message":{"role":"assistant","content":[{"type":"tool_use","id":"toolu_g","name":"Agent","input":{}}]}'
  line '"type":"user","toolUseResult":"Helfer lief als Text","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"toolu_g","content":"Helfer lief als Text"}]}'
  line '"type":"api-request","params":{}'
  human 'Nach dem Fehlschlag: bitte die Zeilen zaehlen.'
  printf 'not json\n'
} > "$tx7"
SS_SESSION=ss7 save --transcript "$tx7"
l="$(SS_SESSION=ss7 list)"
check_not_contains 'skip: a side thread' 'Seitenfaden' "$l"
check_not_contains 'skip: local command output' 'gar nichts' "$l"
check_not_contains 'skip: the compaction summary' 'previous conversation' "$l"
check_not_contains 'skip: a compaction summary with an rc delivery tag is no message' 'dlv_5' "$l"
check_not_contains 'skip: the result of a failed helper call' 'hook blocked' "$l"
check_contains 'a failed helper call keeps the lines before it' 'message: ctrl-y: [rc' "$l"
check_contains 'a failed helper call keeps the line count after it' "L$(grep -n 'Nach dem Fehlschlag' "$tx7" | cut -d: -f1) " "$(grep 'Nach dem Fehlschlag' <<< "$l")"
check_not_contains 'skip: the launch of an async helper' 'Async agent launched' "$l"
check_not_contains 'skip: the notice of a shell command' 'Background command' "$l"
check_contains 'helper: the notification of a finished helper is a box' 'helper: <task-notification><summary>Agent' "$l"
check_contains 'message: a queued rc message names its sender' 'message: ctrl-y: [rc' "$l"
check_contains 'message: without a name, the delivery id' 'message: dlv_77: Bitte pruefen.' "$l"
check_contains 'message: without either, the first word' 'message: postbox: postbox: unread post' "$l"
check_contains 'save: no --carrier says the haystack is only the channel' 'no --carrier' "$out"

# The feedback of a Stop hook that blocked quotes box titles with their delivery marks: no box (ww3d/playbook#734).
# A message of the same form without the feedback's opening stays a message.
tx7b="$fix/ss7b.jsonl"; fresh
{
  js $'Stop hook feedback:\n1 open or unconfirmed boxes in x-save.md: K1 L4 message: ctrl-y: [rc · from ctrl-y] Bitte melden. [rc-delivery: dlv_X]'
  line "\"type\":\"user\",\"isMeta\":true,\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  js $'Kormoranflug bitte heute pruefen.\n[rc-delivery: dlv_Y]'
  line "\"type\":\"user\",\"isMeta\":true,\"message\":{\"role\":\"user\",\"content\":$REPLY}"
} > "$tx7b"
SS_SESSION=ss7b save --transcript "$tx7b"
l="$(SS_SESSION=ss7b list)"
check_not_contains 'stop feedback: the feedback of a Stop hook makes no box' 'dlv_X' "$l"
check_not_contains 'stop feedback: nor a box of its text' 'Stop hook feedback' "$l"
check_contains 'stop feedback: a message of the same form stays a box' 'message: dlv_Y: Kormoranflug bitte heute pruefen.' "$l"

# Case 43: a promise and its revocation are both boxes.
tx8="$fix/ss8.jsonl"; fresh; { said 'Ich baue den Schalter morgen.'; said 'Den Schalter baue ich doch nicht.'; } > "$tx8"
SS_SESSION=ss8 save --transcript "$tx8"
check_contains 'case 43: the promise is a box' 'promise: Ich baue den Schalter morgen.' "$(SS_SESSION=ss8 list)"
check_contains 'case 43: its revocation is a box' 'revoke: Den Schalter baue ich doch nicht.' "$(SS_SESSION=ss8 list)"
# Case 39: a reproach with a promise in one turn: both boxes.
tx9="$fix/ss9.jsonl"; fresh; { human 'Du hast schon wieder nicht gefragt!'; said 'Ich frage ab jetzt vor jedem Push.'; } > "$tx9"
SS_SESSION=ss9 save --transcript "$tx9"
check_contains 'case 39: the reproach is a box' 'human: Du hast schon wieder nicht gefragt!' "$(SS_SESSION=ss9 list)"
check_contains 'case 39: the promise is a box' 'promise: Ich frage ab jetzt vor jedem Push.' "$(SS_SESSION=ss9 list)"
# Case 42: a claim about a carrier is checked against that carrier.
tx10="$fix/ss10.jsonl"; fresh; { said 'Ich habe den Kasten in #11 geschlossen.'; } > "$tx10"
body ww3d_playbook_11 '- [ ] offen'
SS_SESSION=ss10 save --carrier ww3d/playbook#11 --transcript "$tx10"
check_contains 'case 42: the claim the carrier does not hold is a box' 'done: Ich habe den Kasten in #11 geschlossen.' "$(SS_SESSION=ss10 list)"
body ww3d_playbook_11 '- [x] Ich habe den Kasten in #11 geschlossen.'
SS_SESSION=ss10 save --carrier ww3d/playbook#11 --transcript "$tx10"
expect 'case 42: the carrier holds it, exit 0' 0 "$rc"

# The cursor goes by line number when the saved uuid is empty.
tx13="$fix/ss13.jsonl"; fresh; { said 'Die Arbeit laeuft.'; said 'Die Arbeit laeuft weiter.'; human 'Bitte danach die Doku kuerzen.'; } > "$tx13"
jq -n --arg t "$tx13" '{cursor: {transcript: $t, line: 2, uuid: ""}}' > "$proj/.agent/state/ss13.json"
SS_SESSION=ss13 save --transcript "$tx13"
check_contains 'cursor: an empty saved uuid goes by the line number' 'uuid not found, after L2 by line number' "$out"
check_contains 'cursor: the line after it is listed' 'human: Bitte danach die Doku kuerzen.' "$(SS_SESSION=ss13 list)"

# A slash command of the maintainer with arguments is an input.
tx14="$fix/ss14.jsonl"; fresh
human '<command-name>/dev-task</command-name><command-args>ww3d/x#1 bitte ohne Hook</command-args>' > "$tx14"
SS_SESSION=ss14 save --transcript "$tx14"
check_contains 'slash: a command with arguments is a box of the maintainer' 'human: /dev-task ww3d/x#1 bitte ohne Hook' "$(SS_SESSION=ss14 list)"

# Without CLAUDE_PROJECT_DIR the project is the cwd the transcript names, not the folder save runs in.
proj17="$fix/ss-proj17"; mkdir -p "$proj17" "$fix/ss-elsewhere"
tx17="$fix/ss17.jsonl"; fresh; js "$proj17"
{ line "\"type\":\"user\",\"cwd\":$REPLY,\"origin\":{\"kind\":\"human\"},\"message\":{\"role\":\"user\",\"content\":\"Bitte sichern.\"}"; } > "$tx17"
out="$(cd "$fix/ss-elsewhere" && env -u CLAUDE_PROJECT_DIR PATH="$forge_bin:$PATH" TMPDIR="$cs_tmp" \
  CLAUDE_CODE_SESSION_ID=ss17 bash "$ss" save --transcript "$tx17" 2>&1)"; rc=$?
present_file 'root: the work list lies in the project of the transcript' "$proj17/.agent/state/ss17-save.md"
absent_file 'root: not in the folder save ran in' "$fix/ss-elsewhere/.agent/state/ss17-save.md"

# A jq that ends its lines with CR LF (jq for Windows) still matches and keeps what the tool closed.
mkdir -p "$fix/ss-crbin"; real_jq="$(command -v jq)"
{ printf '#!/usr/bin/env bash\nset -o pipefail\n"%s" "$@" | ' "$real_jq"; printf '%s\n' "awk '{ printf \"%s\\r\\n\", \$0 }'"; } > "$fix/ss-crbin/jq"
chmod +x "$fix/ss-crbin/jq"
expect 'crlf: the stand-in ends its lines with CR LF' 'a\r\n' "$(echo '"a"' | "$fix/ss-crbin/jq" -r . | od -An -c | tr -d ' \n')"
tx19="$fix/ss19.jsonl"; fresh; { human 'Bitte ohne Sperre und ohne Schalter bauen.'; said 'Ich baue den Schalter morgen.'; } > "$tx19"
body ww3d_playbook_19 'Bitte ohne Sperre und ohne Schalter bauen.'
cr_save() { out="$(cd "$proj" && PATH="$fix/ss-crbin:$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
  CLAUDE_CODE_SESSION_ID=ss19 bash "$ss" save --carrier ww3d/playbook#19 --transcript "$tx19" 2>&1)"; rc=$?; }
cr_save
check_not_contains 'crlf: a sentence the carrier holds whole is no box' 'Bitte ohne Sperre' "$(SS_SESSION=ss19 list)"
ss_close ss19 'der Schalter kommt morgen'
cr_save
expect 'crlf: the closed box stays closed, exit 0' 0 "$rc"

# The command the rules name runs directly: git keeps it executable.
expect 'mode: session-state.sh is executable in git' 100755 "$(git -C "$hooks" ls-files -s session-state.sh | cut -c1-6)"

# The tool and the hook both ask for a save at the mark: the second save of a run without a new line since
# the cursor finds nothing.
tx48="$fix/ss48.jsonl"; fresh; human 'Bitte die Marke fuer beide Ausloeser pruefen und dann weiter.' > "$tx48"
SS_SESSION=ss48 save --transcript "$tx48"
expect 'twice: the first save lists the sentence of the human, exit 0' 0 "$rc"
check_contains 'twice: the sentence of the human is an open box' '- [ ] L1 ' "$(SS_SESSION=ss48 list)"
ss_close ss48 'die Marke prueft der naechste Schritt'
SS_SESSION=ss48 save --transcript "$tx48"
expect 'twice: with the box closed, exit 0' 0 "$rc"
SS_SESSION=ss48 save --transcript "$tx48"
expect 'twice: a second save without a new line since the cursor ends with 0' 0 "$rc"
expect 'twice: it writes no new box, the unchecked one walks on' "0 1" \
  "$(l="$(SS_SESSION=ss48 list)"; echo "$(grep -c '^- \[ \]' <<< "$l") $(grep -c '^- \[u\]' <<< "$l")")"
# A run that keeps no transcript (hl without persistence): the save fails and names the transcript.
SS_SESSION=ss49 save --transcript "$fix/ss49-missing.jsonl"
expect 'no transcript: exit 2' 2 "$rc"
check_contains 'no transcript: the output names it' "$fix/ss49-missing.jsonl" "$out"

finish
