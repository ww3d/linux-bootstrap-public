#!/usr/bin/env bash
# Hook suite section: the inputs a save works off once they stood open through three cuts (lib/cutlist.sh,
# ww3d/playbook#750, decision 9) - stage a (a carrier holds it, by id or whole text), stage b (an own later rc call
# settles a message), stage d (the rest as old open, without a duty), the event log beside the lists and its balance,
# the short id and the handover receipt.
# Run alone: bash .claude/hooks/tests/cases/old-open.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# No network and no real clock: the clock is TICKS_NOW.
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

c="$fix/old-open"; mkdir -p "$c/proj"
export CLAUDE_PROJECT_DIR="$c/proj" TICKS_TRANSCRIPT="$c/transcript.jsonl" TICKS_NOW="2026-11-25T12:00:00Z"
: > "$TICKS_TRANSCRIPT"
# shellcheck source=SCRIPTDIR/../../lib/state.sh
. "$hooks/lib/state.sh"
side() { ticks_side "$1"; }
spec() { # title, kind, then key=text pairs -> a spec file's path on stdout
  local f="$c/spec-$RANDOM$RANDOM.json" t="$1" k="$2"; shift 2
  jq -n --arg t "$t" --arg k "$k" '{title: $t, gate: "view", sections: [{title: "History without a carrier", text: "x"}],
    boxes: [$ARGS.positional[] | capture("^(?<key>[^=]+)=(?<text>.*)$")
      | {key, title: .text, section: "History without a carrier", rule: "core", core: .text, kind: $k, at: "2026-11-25T11:00:00Z"}]}' \
    --args "$@" > "$f"
  printf '%s' "$f"
}
make_cut() { # session, source, spec, held file ('' none), olds... -> the view
  local v s="$1" src="$2" sp="$3" h="$4"; shift 4
  v="$(cutlist_reserve "$s")" && cutlist_build "$v" "$sp" "$s" "$src" "$h" 0 "$@" && printf '%s' "$v"
}
carry() { # session, view, times -> the view after that many empty saves
  local v="$2" i
  for ((i = 0; i < $3; i++)); do v="$(make_cut "$1" save "$(spec empty message)" "" "$(side "$v")")"; done
  printf '%s' "$v"
}
state_of() { # view, key -> open, x or u
  jq -r --arg k "$2" "$ticks_state_jq"' with_state | .boxes[] | select(.key == $k) | .state' "$(side "$1")" | tr -d '\r'
}
ev_states() { # session, key -> the states of its events, in order
  jq -r --arg k "$2" 'select(.key == $k) | .state' "$(cutlist_dir "$1")/events.jsonl" | tr -d '\r' | paste -sd ' ' -
}

echo "== stage d: an input open through three cuts is old open, without a duty =="
v="$(make_cut A save "$(spec one message 'A:m1=Bitte die Liste pruefen und melden.')" "")"
v="$(carry A "$v" 2)"
expect "  after two carries the input is still open with a duty" "1 0" \
  "$(ticks_count A) $(ticks_count A old)"
v="$(carry A "$v" 1)"
expect "  the third carry takes it to old open" "0 1" "$(ticks_count A) $(ticks_count A old)"
expect "  it stays open in its list" open "$(state_of "$v" A:m1)"
check_contains "  pending --old names it with its short id" "in-" "$(ticks_pending A old)"
expect "  pending names it no more" "" "$(ticks_pending A)"
expect "  the guard counts no old entry" 0 "$(ticks_guard_count "$v")"
expect "  the event log says created, then old" "created old" "$(ev_states A A:m1)"
v="$(carry A "$v" 1)"
expect "  a further save does not age it again" "created old" "$(ev_states A A:m1)"

echo "== stage d: an own sentence and a compaction are no stage =="
v="$(make_cut B save "$(spec one promise 'B:p=Ich pruefe die Liste morgen.')" "")"
v="$(carry B "$v" 3)"
expect "  an own sentence is never old open" 0 "$(ticks_count B old)"
v="$(make_cut C save "$(spec one human 'C:h=Mach das bitte heute noch fertig.')" "")"
for i in 1 2 3; do v="$(make_cut C compact "$(spec empty message)" "" "$(side "$v")")"; done
expect "  a cut without a save ages nothing" "1 0" "$(ticks_count C) $(ticks_count C old)"
v="$(carry C "$v" 1)"
check_contains "  a sentence of the maintainer goes out once as a card (oldHuman)" "Mach das bitte heute noch fertig." \
  "$(jq -r '.oldHuman[]?.sentence' "$(side "$v")" | tr -d '\r')"
check_contains "  and the cut's balance names it" "Mach das bitte heute noch fertig." \
  "$(cutlist_balance "$v" | jq -r '.oldHuman[]?.sentence' | tr -d '\r')"

echo "== a slash command alone is no sentence of the maintainer (ww3d/playbook#750) =="
v="$(MSYS_NO_PATHCONV=1 make_cut SL save "$(MSYS_NO_PATHCONV=1 spec one human 'SL:c=/compact' 'SL:r=/dev-task "Auftrag lesen"' 'SL:h=Mach das bitte fertig.')" "")"
expect "  /compact is closed by the tool at its first cut, the other two inputs stay open" "x open open" \
  "$(state_of "$v" SL:c) $(state_of "$v" 'SL:r') $(state_of "$v" SL:h)"
expect "  it counts as neither open nor old open: two with a duty" "2 0" "$(ticks_count SL) $(ticks_count SL old)"
expect "  its event says closed" "created closed" "$(ev_states SL SL:c)"
vm="$(MSYS_NO_PATHCONV=1 make_cut SM compact "$(MSYS_NO_PATHCONV=1 spec one human 'SM:c=/compact' 'SM:h=Mach das bitte fertig.')" "")"
expect "  a cut that is no save closes it too, and only it" "x open" "$(state_of "$vm" SM:c) $(state_of "$vm" SM:h)"
v="$(carry SL "$v" 3)"
expect "  after three carries the two others are old open, /compact is not" "0 2" "$(ticks_count SL) $(ticks_count SL old)"
expect "  no purple card names it, the sentences stay" "2 0" \
  "$(jq '.oldHuman | length' "$(side "$v")" | tr -d '\r') $(jq '[.oldHuman[] | select(.sentence == "/compact")] | length' "$(side "$v")" | tr -d '\r')"

echo "== stage a: a carrier holds a carried input, by its id or its whole text =="
v="$(make_cut D save "$(spec one message 'D:i=Bitte den Export pruefen.' 'D:t=Bitte den Index neu bauen.')" "")"
v="$(carry D "$v" 2)"
printf '{"D:i":{"ref":"o/r#7","pair":"id"},"D:t":{"ref":"o/r#8","pair":"exact"}}' > "$c/held-d.json"
v="$(make_cut D save "$(spec empty message)" "$c/held-d.json" "$(side "$v")")"
expect "  both close before they age" "x x 0" "$(state_of "$v" D:i) $(state_of "$v" D:t) $(ticks_count D old)"
expect "  the evidence names the pair" "id exact" \
  "$(jq -r '[.journal[] | select(.ref == "o/r#7" or .ref == "o/r#8") | .evidence.pair] | join(" ")' "$(side "$v")" | tr -d '\r')"
check_contains "  the event says closed with its carrier" '"state":"closed"' "$(grep -F '"key":"D:i"' "$(cutlist_dir D)/events.jsonl")"

echo "== stage b: an own later rc call settles a message =="
msg='[rc ← from ctrl-a · msg_A1] Bitte die Zahlen nachreichen.'
v="$(make_cut E save "$(spec one message "E:a=$msg" 'E:s=ctrl-b: Bitte Bescheid geben, wenn der Lauf gruen ist.' \
  'E:n=[rc ← from ctrl-c · msg_C3] Wie weit ist der Bau?')" "")"
jq '(.boxes[] | select(.key == "E:s")) .dlv = "dlv_S2"' "$(side "$v")" > "$c/e.json" && ticks_write "$(side "$v")" < "$c/e.json"
v="$(carry E "$v" 2)"
printf '{"answered":{"msg_A1":true},"sent":{"ctrl-b dlv_S2":true,"ctrl-c ok":true}}' > "$c/settle-e.json"
v="$(cutlist_settle="$c/settle-e.json" make_cut E save "$(spec empty message)" "" "$(side "$v")")"
expect "  rc answer with its message id settles it" x "$(state_of "$v" E:a)"
expect "  rc send to the sender naming the delivery settles it" x "$(state_of "$v" E:s)"
expect "  an answer that names no id settles nothing: old open" "open 1" "$(state_of "$v" E:n) $(ticks_count E old)"
expect "  the journal says settled" "settled settled" \
  "$(jq -r '[.journal[] | select(.ref == "settled") | .evidence.kind] | join(" ")' "$(side "$v")" | tr -d '\r')"
msg='[rc ← from ctrl-a · msg_A1] Bitte die Zahlen nachreichen.'
vf="$(make_cut SF save "$(spec one message "SF:a=$msg")" "")"
vf="$(carry SF "$vf" 2)"
printf '{"answered":{"msg_A1":true},"sent":{}}' > "$c/settle-f.json"
vf="$(cutlist_settle="$c/settle-f.json" make_cut SF compact "$(spec empty message)" "" "$(side "$vf")")"
expect "  a cut that is no save leaves a due answered message open" "open" "$(state_of "$vf" SF:a)"
vf="$(cutlist_settle="$c/settle-f.json" make_cut SF save "$(spec empty message)" "" "$(side "$vf")")"
expect "  the cut that ages settles it" "x" "$(state_of "$vf" SF:a)"

echo "== stage b: the own calls of a transcript =="
tx="$c/settle.jsonl"
{
  jq -nc '{type: "assistant", message: {content: [{type: "tool_use", name: "Bash", input: {command: "rc answer msg_X9 \"ok\""}}]}}'
  jq -nc '{type: "assistant", message: {content: [{type: "tool_use", name: "Bash", input: {command: "cd x && rc send ctrl-b \"dlv_S2 erledigt\" --no-answer"}}]}}'
  jq -nc '{type: "assistant", message: {content: [{type: "tool_use", name: "Bash", input: {command: "rc report \"https://x msg_R1\" --to ctrl-r"}}]}}'
  jq -nc '{type: "assistant", message: {content: [{type: "tool_use", name: "Bash", input: {command: "rc report \"msg_N0\""}}]}}'
  jq -nc '{type: "assistant", message: {content: [{type: "tool_use", name: "Bash", input: {command: "echo rc send ctrl-z dlv_Z0"}}]}}'
} > "$tx"
mkdir -p "$c/w"
expect "  answer, send and report --to settle; report without --to and a quoted call do not" \
  '{"answered":{"msg_X9":true},"sent":{"ctrl-b dlv_S2":true,"ctrl-r msg_R1":true}}' "$(state_settle_calls "$tx" "$c/w")"

echo "== a backlog of 1,000 inputs works off in one save =="
# The spec through a file: 1,000 entries outgrow a command line under Windows (32,767 characters).
jq -n '{title: "many", gate: "view", sections: [{title: "History without a carrier", text: "x"}],
  boxes: [range(1; 1001) | {key: "F:k\(.)", title: "Alte Meldung Nummer \(.) ohne Antwort.", section: "History without a carrier",
    rule: "core", core: "Alte Meldung Nummer \(.) ohne Antwort.", kind: "message", at: "2026-11-25T11:00:00Z"}]}' > "$c/many.json"
v="$(make_cut F save "$c/many.json" "")"
v="$(carry F "$v" 3)"
expect "  all 1,000 are old open, none with a duty" "0 1000" "$(ticks_count F) $(ticks_count F old)"
expect "  each one event old" 1000 "$(grep -c '"state":"old"' "$(cutlist_dir F)/events.jsonl")"

echo "== the event log balances with the lists =="
for s in A D E F; do
  led="$(ticks_ledger "$s" "" '[.[] | select(.state == "open")] | length')"
  expect "  session $s: open by its events = open in its lists" "$led" "$(ticks_events_balance "$s" | jq -r .open | tr -d '\r')"
done

echo "== the short id =="
k1="$(jq -rn "$ticks_state_jq"' "S1:L12 message: Bitte pruefen." | sid' | tr -d '\r')"
expect "  in- plus eight Crockford characters" 1 "$(grep -cE '^in-[0-9A-HJKMNP-TV-Z]{8}$' <<< "$k1")"
expect "  the same key, the same id" "$k1" "$(jq -rn "$ticks_state_jq"' "S1:L12 message: Bitte pruefen." | sid' | tr -d '\r')"
dups="$(jq -rn "$ticks_state_jq"' [range(0; 3000) | "S:L\(.) message: Text \(.)" | sid] | length - (unique | length)' | tr -d '\r')"
expect "  3,000 keys, no id twice" 0 "$dups"

echo "== an open events.jsonl a reader holds takes the next lines (Windows) =="
v="$(make_cut G save "$(spec one message 'G:a=Bitte melden.')" "")"
exec 9< "$(cutlist_dir G)/events.jsonl"
v="$(carry G "$v" 3)"; rc=$?
exec 9<&-
expect "  the save ends and writes its event" "0 created old" "$rc $(ev_states G G:a)"

echo "== the handover receipt =="
v="$(make_cut H save "$(spec one message 'H:a=Bitte melden.')" "")"
jq '.check = "ok" | .handedBytes = 4200 | .read = 12 | .captured = 12 | .oldestOpenAt = "2026-11-25T0900Z"' "$(side "$v")" \
  > "$c/h.json" && ticks_write "$(side "$v")" < "$c/h.json"
expect "  one line: bytes of the limit, captured of read, balance, open, oldest" \
  "Handover ok: 4200/10,000 bytes, 12/12 captured, balance ok, 1 open, oldest 3 h" "$(restore_receipt "$v" 1)"
b="$(cutlist_balance "$v")"
expect "  the cut's balance passes the receipt on" "4200 12 12" \
  "$(jq -r '"\(.handedBytes) \(.read) \(.captured)"' <<< "$b" | tr -d '\r')"
jq '.oldestOpenAt = "2026-11-25T09:00:00.000Z"' "$(side "$v")" > "$c/h2.json" && ticks_write "$(side "$v")" < "$c/h2.json"
expect "  a time with seconds gives the same age" "oldest 3 h" "$(restore_receipt "$v" 1 | grep -o 'oldest [^,]*')"
expect "  a list it cannot read: the line says so" "Handover not checked: the list of this cut is not readable" \
  "$(restore_receipt "$c/no-such-list.md" 1)"
jq -r --arg now "$(ticks_now)" "${restore_receipt_jq:?}"' receipt' "$(side "$v")" > "$c/receipt.txt"
expect "  the small file restore_write leaves gives the line of the list" "$(restore_receipt "$v" 1)" \
  "$(restore_receipt "" 1 "$c/receipt.txt")"
: > "$c/empty.txt"
expect "  an empty small file: the list is read" "$(restore_receipt "$v" 1)" "$(restore_receipt "$v" 1 "$c/empty.txt")"

echo "== the weekly sample of what expired =="
mkdir -p "$(cutlist_dir S)"
printf '%s\n' '# Expired' '- S:a 2026-11-20T1000Z promise Eins.' '- S:b 2026-11-21T1000Z done Zwei.' '- S:c 2026-11-22T1000Z decision Drei.' \
  > "$(cutlist_dir S)/expired.md"
out="$(bash "$hooks/ticks.sh" sample --expired 2 --session S | tr -d '\r')"
expect "  two lines drawn" 2 "$(grep -c . <<< "$out")"
expect "  each one a line of expired.md, none twice" 2 \
  "$(grep -xFf <(grep '^- ' "$(cutlist_dir S)/expired.md") <<< "$out" | sort -u | grep -c .)"
expect "  without a number: every line, up to 20" 3 "$(bash "$hooks/ticks.sh" sample --expired --session S | grep -c .)"
bash "$hooks/ticks.sh" sample --expired --session no-such > /dev/null 2>&1; rc=$?
expect "  a session without expired.md: exit 2" 2 "$rc"
bash "$hooks/ticks.sh" sample --expired 0 --session S > /dev/null 2>&1; rc=$?
expect "  a count of 0: exit 2" 2 "$rc"

echo "== each failure is passed on =="
v="$(make_cut J save "$(spec one message 'J:a=Bitte melden.')" "")"
e="$(cutlist_dir J)/events.jsonl"; rm -f "$e"; mkdir -p "$e"
out="$(make_cut J save "$(spec one message 'J:b=Bitte auch das melden.')" "" "$(side "$v")" 2>&1)"; rc=$?
expect "  a save that cannot write the event log fails" 2 "$rc"
check_contains "  and names the file" "events.jsonl" "$out"
out="$(ticks_events_after "$(side "$v")" 0 2>&1)"; rc=$?
expect "  a close that cannot write it passes it on" 2 "$rc"
check_contains "  and names the file" "cannot write" "$out"
out="$(restore_first_box "$(side "$v")" J self-check "self-check: x" 2>&1)"; rc=$?
expect "  a restore box that cannot write it fails, the box stands" "2 1" \
  "$rc $(jq '[.boxes[] | select(.key == "J:self-check")] | length' "$(side "$v")" | tr -d '\r')"
out="$(state_settle_calls "$c/no-such-transcript.jsonl" "$c/w" 2>&1)"; rc=$?
expect "  settle without a readable transcript fails, so the save names it" 2 "$rc"

finish
