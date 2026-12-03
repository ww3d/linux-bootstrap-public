#!/usr/bin/env bash
# Hook suite section: ticks.sh, changes at a carrier, check, time checks and an unreachable forge
# Run alone: bash .claude/hooks/tests/cases/ticks-check.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../ticks-setup.sh
. "$here/ticks-setup.sh"

echo "== no network: the box becomes [u] nicht pruefbar, never [x] =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_G
v="$(new_list down 2)"; touch "$GH_DOUBLE_WORLD.down"
out="$(close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v")"; rc=$?
expect "forge unreachable: exit 3 and [u]" "3 u" "$rc $(mark_of "$v" K1)"
if grep -qE '^- \[u\] K1 Kasten 1 -> nicht pruefbar: ' "$v"; then ok "  the view says nicht pruefbar with the reason" "u"; else bad "  the view says nicht pruefbar with the reason" "$(grep 'K1 ' "$v")" "u"; fi
out="$(PLAYBOOK_CARRIER_TEXT_CMD="" bash "$ticks" close K2 erledigt q900 --list "$v" 2>&1)"; rc=$?
expect "no channel for a question: [u], never [x]" "3 u" "$rc $(mark_of "$v" K2)"

echo "== changes: what counts and what does not =="
new_world
. "$hooks/lib/resolve.sh"
resolve_snapshot "" "o/r#1" > "$t/s0.json"
expect "first sight of a carrier is no change" "0" "$(resolve_changes "$t/s0.json" "$t/s0.json" '[]' | jq '.["o/r#1"] | length' | tr -d '\r')"
world_set '.issues["o/r#1"].comments.nodes += [{databaseId: 102, id: "C102", url: "u", createdAt: "2026-11-20T12:30:00Z", lastEditedAt: null, author: {login: "bot"}, editor: null, body: "Beleg"}]
  | .issues["o/r#1"].updatedAt = "2026-11-20T12:30:00Z"'
resolve_snapshot "$t/s0.json" "o/r#1" > "$t/s1.json"
expect "a new comment is one change" "comment" "$(resolve_changes "$t/s0.json" "$t/s1.json" '[]' | jq -r '[.["o/r#1"][].kind] | join(",")' | tr -d '\r')"
expect "own evidence is no change" "0" "$(resolve_changes "$t/s0.json" "$t/s1.json" '["102"]' | jq '.["o/r#1"] | length' | tr -d '\r')"
world_set '.issues["o/r#1"].comments.nodes[0].body = "Bitte  X\n pruefen" | .issues["o/r#1"].comments.nodes[0].lastEditedAt = "2026-11-20T12:40:00Z"
  | .issues["o/r#1"].body = "Text des Traegers\n- [x] Punkt" | .issues["o/r#1"].userContentEdits.nodes = [{editedAt: "2026-11-20T12:41:00Z", editor: {login: "alice"}}]
  | .issues["o/r#1"].timelineItems.nodes += [{__typename: "LabeledEvent", id: "E9", createdAt: "2026-11-20T12:42:00Z", actor: {login: "alice"}}]
  | .issues["o/r#1"].updatedAt = "2026-11-20T12:42:00Z"'
resolve_snapshot "$t/s1.json" "o/r#1" > "$t/s2.json"
expect "whitespace, a switched tick box and a label make no change" "0" "$(resolve_changes "$t/s1.json" "$t/s2.json" '[]' | jq '.["o/r#1"] | length' | tr -d '\r')"
world_set '.issues["o/r#1"].updatedAt = "2026-11-20T13:00:00Z"'
resolve_snapshot "$t/s2.json" "o/r#1" > "$t/s3.json"
expect "updatedAt moved without a detail is one change without detail" "without detail" "$(resolve_changes "$t/s2.json" "$t/s3.json" '[]' | jq -r '[.["o/r#1"][].kind] | join(",")' | tr -d '\r')"
world_set '.issues["o/r#1"].comments.nodes |= map(select(.databaseId != 100)) | .issues["o/r#1"].updatedAt = "2026-11-20T13:10:00Z"'
resolve_snapshot "$t/s3.json" "o/r#1" > "$t/s4.json"
expect "a comment seen before and gone now is deleted" "deleted" "$(resolve_changes "$t/s3.json" "$t/s4.json" '[]' | jq -r '[.["o/r#1"][].kind] | join(",")' | tr -d '\r')"
touch "$GH_DOUBLE_WORLD.down"; resolve_snapshot "$t/s4.json" "o/r#1" > "$t/s5.json"; rm -f "$GH_DOUBLE_WORLD.down"
if has_text 'not reachable' "$(jq -r '.["o/r#1"].error' "$t/s5.json")"; then ok "an unreachable forge gives an error, never a stand" "error"; else bad "an unreachable forge gives an error, never a stand" "$(cat "$t/s5.json")" "error"; fi

echo "== check: evidence edited or deleted after the tick, the own account at foreign comments =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_H
v="$(new_list check 2)"
close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v" >/dev/null
close K2 erledigt o/r#3 --list "$v" >/dev/null
bash "$ticks" check "$v" >/dev/null; rc=$?
expect "nothing moved: check finds every box closed" "0 x x" "$rc $(mark_of "$v" K1) $(mark_of "$v" K2)"
world_set '.issues["o/r#1"].comments.nodes |= map(if .databaseId == 101 then .lastEditedAt = "2026-11-20T12:30:00Z" else . end)'
TICKS_NOW="2026-11-20T13:00:00Z" bash "$ticks" check "$v" >/dev/null; rc=$?
expect "evidence edited after the tick reopens its box" "1 ' '" "$rc '$(mark_of "$v" K1)'"
if grep -q 'Beleg nach dem Haken geaendert' "$v"; then ok "  and says so" "said"; else bad "  and says so" "$(grep -A3 'K1 ' "$v")" "said"; fi
world_set 'del(.issues["o/r#3"])'
TICKS_NOW="2026-11-20T13:00:00Z" bash "$ticks" check "$v" >/dev/null
expect "evidence deleted reopens its box" "' '" "'$(mark_of "$v" K2)'"
if grep -q 'Beleg geloescht' "$v"; then ok "  and says so" "said"; else bad "  and says so" "$(grep -A3 'K2 ' "$v")" "said"; fi
new_world; v="$(new_list foreign 1)"; tool_call toolu_I
close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v" >/dev/null
world_set '.issues["o/r#1"].comments.nodes |= map(if .databaseId == 100 then .lastEditedAt = "2026-11-20T12:30:00Z" | .editor = {login: "bot"} else . end)'
TICKS_NOW="2026-11-20T13:00:00Z" bash "$ticks" check "$v" >/dev/null
expect "the own account edited a foreign comment at a carrier: the box reopens" "' '" "'$(mark_of "$v" K1)'"
if grep -q 'foreign comment edited by bot: o/r#1 100 of alice' "$v"; then ok "  the line for the human names it" "named"; else bad "  the line for the human names it" "$(cat "$v")" "named"; fi

echo "== time checks: evidence, journal, cross-reference, git date; the limit on every forge call =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_L; : > "$t/timeout.log"
v="$(new_list times 3)"
out="$(close K1 erledigt https://github.com/o/r/issues/1#issuecomment-100 --list "$v")"; rc=$?
expect "evidence as old as the change is refused" "1" "$rc"
world_set '.issues["o/r#4"] = (.issues["o/r#3"] | .id = "Io/r#4" | .url = "https://github.com/o/r/pull/4")
  | .issues["o/r#1"].timelineItems.nodes += [{__typename: "CrossReferencedEvent", id: "E4", createdAt: "2026-11-20T09:59:00Z",
      actor: {login: "bot"}, source: {__typename: "PullRequest", url: "https://github.com/o/r/pull/4"}}]'
out="$(close K1 erledigt o/r#4 --list "$v")"; rc=$?
expect "a pull request that referenced the carrier only before the change is refused" "1" "$rc"
if grep -q '^5 gh$' "$t/timeout.log" && ! grep -v '^5 gh$' "$t/timeout.log" | grep -q ' gh$'; then
  ok "every forge call runs under the limit of TICKS_TIMEOUT" "timeout 5 gh"
else bad "every forge call runs under the limit of TICKS_TIMEOUT" "$(sort -u "$t/timeout.log" | tr '\n' ' ')" "timeout 5 gh"; fi
touch "$GH_DOUBLE_WORLD.slow"
out="$(close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v")"; rc=$?
rm -f "$GH_DOUBLE_WORLD.slow"
expect "a call past the limit sets [u], never [x]" "3 u" "$rc $(mark_of "$v" K1)"
if has_text 'no answer within 5 s' "$(grep 'K1 ' "$v")"; then ok "  and names the limit" "5 s"; else bad "  and names the limit" "$(grep 'K1 ' "$v")" "5 s"; fi
# shellcheck source=SCRIPTDIR/../../lib/ticks.sh
. "$hooks/lib/ticks.sh"
jq '.journal += [{seq: 99, box: "K2", how: "done", evidence: {ok: true, at: "2026-11-20T09:00:00Z"}, at: "2026-11-20T09:00:00Z", text: "von Hand"}]' \
  "${v%.md}.json" > "$t/j.json"
expect "a journal entry whose evidence is older than the change does not close its box" "open" \
  "$(jq -r "$ticks_state_jq"' with_state | .boxes[] | select(.id == "K2") | .state' "$t/j.json" | tr -d '\r')"
out="$(close K3 erledigt o/r@bad1234 --list "$v")"; rc=$?
expect "a commit with a git date after the change, referenced only before it, stays refused" "1" "$rc"

echo "== check without network, and after it =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_M
v="$(new_list offline 1)"
close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v" >/dev/null
touch "$GH_DOUBLE_WORLD.down"; out="$(bash "$ticks" check "$v" 2>&1)"; rc=$?; rm -f "$GH_DOUBLE_WORLD.down"
expect "check with the forge down: exit 3 and [u], never [x]" "3 u" "$rc $(mark_of "$v" K1)"
bash "$ticks" check "$v" >/dev/null; rc=$?
expect "the next check that reaches the evidence restores the tick" "0 x" "$rc $(mark_of "$v" K1)"

echo "== the own account edits a foreign comment twice =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_N
v="$(new_list twice 1)"
close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v" >/dev/null
world_set '.issues["o/r#1"].comments.nodes |= map(if .databaseId == 100 then .lastEditedAt = "2026-11-20T12:30:00Z" | .editor = {login: "bot"} else . end)'
TICKS_NOW="2026-11-20T13:00:00Z" bash "$ticks" check "$v" >/dev/null
tool_call toolu_O
TICKS_NOW="2026-11-20T13:05:00Z" bash "$ticks" close K1 ungeprueft "Bearbeitung von Hand geprueft" --list "$v" >/dev/null 2>&1
expect "  closed again after the first edit" "u" "$(mark_of "$v" K1)"
world_set '.issues["o/r#1"].comments.nodes |= map(if .databaseId == 100 then .lastEditedAt = "2026-11-20T13:30:00Z" else . end)'
TICKS_NOW="2026-11-20T14:00:00Z" bash "$ticks" check "$v" >/dev/null; rc=$?
expect "a second edit of the same foreign comment reopens the box again" "1 ' '" "$rc '$(mark_of "$v" K1)'"

echo "== own pull request and own commit at a carrier are no change; real edits are =="
new_world
resolve_snapshot "" "o/r#1" > "$t/o0.json"
world_set '.issues["o/r#1"].timelineItems.nodes += [
    {__typename: "CrossReferencedEvent", id: "E20", createdAt: "2026-11-20T12:10:00Z", actor: {login: "bot"}, source: {__typename: "PullRequest", url: "https://github.com/o/r/pull/3"}},
    {__typename: "ReferencedEvent", id: "E21", createdAt: "2026-11-20T12:11:00Z", actor: {login: "bot"}, commit: {oid: "abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}}]
  | .issues["o/r#1"].updatedAt = "2026-11-20T12:11:00Z"'
resolve_snapshot "$t/o0.json" "o/r#1" > "$t/o1.json"
expect "foreign: both events are changes" "2" "$(resolve_changes "$t/o0.json" "$t/o1.json" '[]' | jq '.["o/r#1"] | length' | tr -d '\r')"
expect "own pull request and own commit: none" "0" \
  "$(resolve_changes "$t/o0.json" "$t/o1.json" '["o/r#3", "abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"]' | jq '.["o/r#1"] | length' | tr -d '\r')"
world_set '.issues["o/r#1"].body = "Ganz anderer Text"
  | .issues["o/r#1"].comments.nodes |= map(if .databaseId == 101 then .body = "Neue Aussage" | .lastEditedAt = "2026-11-20T12:20:00Z" else . end)
  | .issues["o/r#1"].userContentEdits.nodes = [{editedAt: "2026-11-20T12:21:00Z", editor: {login: "alice"}}] | .issues["o/r#1"].updatedAt = "2026-11-20T12:21:00Z"'
resolve_snapshot "$t/o1.json" "o/r#1" > "$t/o2.json"
expect "a real edit of text and comment is a change each" "comment edited,text edited" \
  "$(resolve_changes "$t/o1.json" "$t/o2.json" '[]' | jq -r '[.["o/r#1"][].kind] | sort | join(",")' | tr -d '\r')"

echo "== closings at the same time lose none =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_Q
v="$(new_list parallel 3)"
for k in K1 K2 K3; do close "$k" ungeprueft "Grund $k" --list "$v" >/dev/null & done; wait
expect "three closings at once: three journal entries, three [u]" "3 u u u" \
  "$(jq '.journal | length' "${v%.md}.json" | tr -d '\r') $(mark_of "$v" K1) $(mark_of "$v" K2) $(mark_of "$v" K3)"

# 137, the KILL of `timeout -k`, is the time limit for a question to the channel too.
check_contains 'a killed channel call is said as no answer' 'no answer within'   "$(PLAYBOOK_CARRIER_TEXT_CMD='exit 137 #' resolve_question q1)"

finish
