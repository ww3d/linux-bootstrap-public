#!/usr/bin/env bash
# Hook suite section: the hook part of rc's inbox book (lib/inbox.sh, ww3d/playbook#750): ticks.sh close settles, the
# restores take the open inputs from rc open. rc is a stand-in over files; the real one is never asked.
# Run alone: bash .claude/hooks/tests/cases/inbox.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../ticks-setup.sh
. "$here/ticks-setup.sh"

rcw="$t/rc"; mkdir -p "$rcw"
# The stand-in: every call is logged; open, log and show answer from files; "fail-<verb>" makes a verb exit 4.
cat > "$t/bin/rc" <<'RC'
#!/usr/bin/env bash
w="${RC_WORLD:?}"; echo "$*" >> "$w/calls"
[ ! -e "$w/fail-$1" ] || { echo "stand-in: $1 failed" >&2; exit "$(cat "$w/fail-$1" | grep . || echo 7)"; }
case "$1" in
  show) cat "$w/show.json" 2>/dev/null || echo '{"session":{"session":{"seat":"dev-demo"}}}' ;;
  seat) echo '{"holders":[{"session":"rcs_me"}]}' ;;
  log) cat "$w/log.json" ;;
  open) case " $* " in
      *" --json "*) cat "$w/open.json" ;;
      *) jq -r '"\(.seat): \(.open) open", (.items[] | "\(.key) \(.text)")' "$w/open.json" | tr -d '\r' ;;
    esac ;;
esac
RC
chmod +x "$t/bin/rc"
export RC_WORLD="$rcw"

u1=11111111-1111-1111-1111-111111111111; u2=22222222-2222-2222-2222-222222222222
u3=33333333-3333-3333-3333-333333333333
sentence='Bitte den Lauf wiederholen'
hash="$(printf '%s' "$sentence" | sha256sum)"; hash="${hash:0:16}"
open_items() { # items as a JSON array
  jq -n --argjson i "$1" '{seat: "dev-demo", open: ($i | length), oldestAt: ($i[0].at // null), items: $i}' > "$rcw/open.json"
}
one_item='[{"key":"dlv_01WARTET","kind":"delivery","at":"2026-11-20T09:00:00Z","text":"Bericht Reiher"}]'
rc_world() {
  rm -f "$rcw"/calls "$rcw"/fail-* "$rcw"/show.json
  jq -n --arg h "$hash" '{entries: [{kind: "input.recorded", data: {key: "snt_01SATZ", kind: "sentence", promptId: "p1", textHash: $h}}]}' \
    > "$rcw/log.json"
  open_items "$one_item"
}
settles() { grep '^settle ' "$rcw/calls" 2>/dev/null | tr -d '\r' | sed 's/ *$//' | paste -sd ';' -; }
line() { jq -nc --arg u "$1" --arg p "$2" --arg c "$3" '{type: "user", uuid: $u, promptId: $p, message: {content: $c}}'; }
# A list of one input box per argument "<uuid> <kind> <text>".
inputs() { # name, box... -> view path
  local v="$t/$1.md" b u k x boxes=()
  rm -f "$v" "${v%.md}.json"; rm -rf "$t/proj/.agent"; shift
  for b in "$@"; do
    read -r u k x <<< "$b"
    boxes+=("$(jq -nc --arg u "$u" --arg k "$k" --arg x "$x" --arg n "${#boxes[@]}" '{key: "\($u):\($k):\($n)", title: $x,
      core: $x, kind: $k, carriers: ["o/r#1"],
      changes: [{carrier: "o/r#1", kind: "comment", serverId: "100", at: "2026-11-20T10:00:00Z", author: "alice", first: "Bitte X"}]}')")
  done
  printf '%s\n' "${boxes[@]}" | jq -s '{title: "Eingaben", boxes: .}' > "$v.spec"
  bash "$ticks" open "$v" "$v.spec" > /dev/null
  printf '%s' "$v"
}
fresh_tx() {
  : > "$TICKS_TRANSCRIPT"
  { line "$u1" p1 "$sentence"; line "$u2" p2 'Siehe dlv_01ANDERE. [rc-delivery: dlv_01EIGEN]'
    line "$u3" p3 'Noch ein Satz'; } >> "$TICKS_TRANSCRIPT"
}
msg="$u2 message Siehe dlv_01ANDERE. [rc-delivery: dlv_01EIGEN]"
hum="$u1 human $sentence"

echo "== close settles the input in rc's book, by the kind of the close =="
new_world; fresh_tx; rc_world; tool_call toolu_A
v="$(RC_SESSION=rcs_me inputs kinds "$msg" "$hum" "$msg" "$u3 message ohne Nummer")"
out="$(RC_SESSION=rcs_me close K1 gelesen K1.1 "nur zur Kenntnis" --list "$v")"; rc=$?
expect "gelesen settles the delivery of the box as info" "0 settle dlv_01EIGEN --info" "$rc $(settles)"
rc_world
out="$(RC_SESSION=rcs_me close K2 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v")"; rc=$?
expect "a sentence is found by promptId and hash; a comment is carried" \
  "0 settle snt_01SATZ --carried https://github.com/o/r/issues/1#issuecomment-101" "$rc $(settles)"
rc_world
out="$(RC_SESSION=rcs_me close K3 erledigt o/r@abc1234 --list "$v")"; rc=$?
expect "a commit is done" "0 settle dlv_01EIGEN --done o/r@abc1234" "$rc $(settles)"
rc_world; tool_call toolu_B
out="$(RC_SESSION=rcs_me close K4 ungeprueft "Traeger ist privat" --list "$v")"; rc=$?
expect "a box without a key settles nothing" "0 " "$rc $(settles)"
rc_world; tool_call toolu_B2
w="$(RC_SESSION=rcs_me inputs unproven "$msg")"
out="$(RC_SESSION=rcs_me close K1 ungeprueft "Traeger ist privat" --list "$w")"; rc=$?
expect "ungeprueft is no receipt, even for a box with a key" "0 u " "$rc $(mark_of "$w" K1) $(settles)"

echo "== a message without its transcript line names only the delivery of its own marker =="
rc_world; tool_call toolu_B3
w="$(RC_SESSION=rcs_me inputs fallback "44444444-4444-4444-4444-444444444444 message Siehe dlv_01ANDERE. [rc-delivery: dlv_01EIGEN]")"
out="$(RC_SESSION=rcs_me close K1 gelesen K1.1 "nur zur Kenntnis" --list "$w")"; rc=$?
expect "a delivery it only mentions is left alone" "0 settle dlv_01EIGEN --info" "$rc $(settles)"

echo "== never a guessed key: a queued sentence rc never recorded leaves the turn's sentence open =="
rc_world
queued=55555555-5555-5555-5555-555555555555
jq -nc --arg u "$queued" '{type: "attachment", uuid: $u, attachment: {type: "queued_command", prompt: "Und noch dies"}}'   > "$t/queued.jsonl"
{ line "$u1" p1 "$sentence"; cat "$t/queued.jsonl"; } > "$TICKS_TRANSCRIPT"
tool_call toolu_B4
w="$(RC_SESSION=rcs_me inputs guess "$queued human Und noch dies")"
out="$(RC_SESSION=rcs_me close K1 gelesen K1.1 "nur zur Kenntnis" --list "$w")"; rc=$?
expect "the box closes, nothing is settled" "0 x " "$rc $(mark_of "$w" K1) $(settles)"
check_contains "  the warning names box and promptId" "K1 is closed in the list only: rc holds no sentence with promptId p1" "$out"
absent_file "  and nothing waits for a later guess" "$t/proj/.agent/state/ticks/inbox-settle.pending"
fresh_tx

echo "== rc missing or refusing: the list closes, one line says so, the settle is tried again =="
new_world; fresh_tx; rc_world; tool_call toolu_C
v="$(inputs without "$msg" "$msg")"
out="$(close K1 gelesen K1.1 "ohne rc geschlossen" --list "$v")"; rc=$?
expect "without rc the box closes" "0 x" "$rc $(mark_of "$v" K1)"
check_contains "  and the line names why" "closed in the list only, not in rc's inbox book: no rc session" "$out"
: > "$rcw/fail-settle"
out="$(RC_SESSION=rcs_me close K2 gelesen K2.1 "rc lehnt gerade ab" --list "$v")"; rc=$?
expect "a refused settle does not block the close" "0 x" "$rc $(mark_of "$v" K2)"
check_contains "  it says the settle comes later" "tried again at the next save or restore" "$out"
pending="$t/proj/.agent/state/ticks/inbox-settle.pending"
check_contains "  and keeps it" "dlv_01EIGEN" "$(cat "$pending" 2>/dev/null)"

start() { # source -> the context the hook hands to the session
  jq -nc --arg src "$1" '{session_id: "s-inbox", hook_event_name: "SessionStart", source: $src}' \
    | CLAUDE_PROJECT_DIR="$t/proj" bash "$restore_cs" | jq -r '.hookSpecificOutput.additionalContext' | tr -d '\r'
}
rm -f "$rcw/fail-settle" "$rcw/calls"
out="$(RC_SESSION=rcs_me start resume)"
expect "the next start settles what waited" "settle dlv_01EIGEN --info" "$(settles)"
absent_file "  and drops the waiting file" "$pending"

echo "== every start without a restore file hands over the open inputs =="
for src in startup resume fork; do
  out="$(RC_SESSION=rcs_me start "$src")"
  check_contains "$src: the open input of the seat" "dlv_01WARTET Bericht Reiher" "$out"
done
check_contains "  with the way to close it" "ticks.sh close <key>" "$out"
check_contains "  asked for the own seat" "open --seat dev-demo" "$(cat "$rcw/calls")"
open_items '[]'
expect "nothing open: silent" "" "$(RC_SESSION=rcs_me start resume)"
: > "$rcw/fail-open"
check_contains "rc open failing: a warning line" "Warning: rc open not available (rc open ended with exit 7)" \
  "$(RC_SESSION=rcs_me start resume)"
rm -rf "$t/proj/.agent"
expect "without rc and without lists: silent" "" "$(start startup)"

echo "== weitergegeben: the box closes only once rc forwarded it =="
new_world; fresh_tx; rc_world; tool_call toolu_D
v="$(RC_SESSION=rcs_me inputs forward "$msg")"
: > "$rcw/fail-settle"
out="$(RC_SESSION=rcs_me close K1 weitergegeben ctrl-demo --list "$v")"; rc=$?
expect "refused by rc: the box stays open" "1 ' '" "$rc '$(mark_of "$v" K1)'"
out="$(close K1 weitergegeben ctrl-demo --list "$v")"; rc=$?
expect "without rc: the box stays open" "1 ' '" "$rc '$(mark_of "$v" K1)'"
rc_world
out="$(RC_SESSION=rcs_me close K1 weitergegeben ctrl-demo --list "$v")"; rc=$?
expect "forwarded: the box closes" "0 x settle dlv_01EIGEN --forwarded ctrl-demo" "$rc $(mark_of "$v" K1) $(settles)"

echo "== close by the key rc open shows =="
new_world; fresh_tx; rc_world; tool_call toolu_E
v="$(RC_SESSION=rcs_me inputs bykey "$msg" "$hum")"
out="$(RC_SESSION=rcs_me close dlv_01EIGEN gelesen "nur zur Kenntnis" --list "$v")"; rc=$?
expect "a delivery key closes its box" "0 x settle dlv_01EIGEN --info" "$rc $(mark_of "$v" K1) $(settles)"
rc_world
out="$(RC_SESSION=rcs_me close snt_01SATZ erledigt o/r@abc1234 --list "$v")"; rc=$?
expect "a sentence key closes its box" "0 x settle snt_01SATZ --done o/r@abc1234" "$rc $(mark_of "$v" K2) $(settles)"
rc_world
out="$(RC_SESSION=rcs_me close dlv_01FREMD abgelegt "kein Auftrag" --list "$v")"; rc=$?
expect "a key without a box is settled in rc alone" "0 settle dlv_01FREMD --info" "$rc $(settles)"
out="$(close dlv_01FREMD abgelegt "kein Auftrag" --list "$v")"; rc=$?
expect "  without rc it is refused, not dropped" "1" "$rc"

n="$(bash -c 'set -o pipefail; . "$1/lib/resolve.sh"; . "$1/lib/ticks.sh"
  big=$'"'"'dlv_01GROSS\n'"'"'"$(head -c 200000 /dev/zero | tr "\0" a)"
  ticks_id_found "$big" "{\"key\":\"dlv_01GROSS\",\"dlv\":\"dlv_01GROSS\"}"; echo $?' _ "$hooks")"
expect "an input's number early in a large evidence is found" 0 "$n"

echo "== erledigt by a key without a box passes the evidence check (ww3d/playbook#688) =="
ref=https://github.com/o/r/issues/1#issuecomment-101
bykey() { # key -> output; exit of the tool
  RC_SESSION=rcs_me close "$1" erledigt "$ref" --list "$v"
}
rc_world
out="$(bykey dlv_01WARTET)"; rc=$?
expect "a reference without the input's text is refused, nothing settled" "1 " "$rc $(settles)"
check_contains "  it names the text it looked for" "the text of the input is not in" "$out"
rc_world; open_items '[{"key":"dlv_01WARTET","kind":"delivery","at":"2026-11-20T09:00:00Z","text":"X geprueft"}]'
out="$(bykey dlv_01WARTET)"; rc=$?
expect "a reference holding the text settles" "0 settle dlv_01WARTET --carried $ref" "$rc $(settles)"
long="X geprueft, passt $(printf 'a%.0s' $(seq 1 117)) halbesWort"
# The reference holds the whole words only: the half one is nowhere in it.
jq --arg b "${long% halbesWort} dann" 'walk(if . == "X geprueft, passt" then $b else . end)' "$GH_DOUBLE_WORLD" > "$GH_DOUBLE_WORLD.new" && mv "$GH_DOUBLE_WORLD.new" "$GH_DOUBLE_WORLD"
rc_world; open_items "$(jq -nc --arg x "${long:0:140}" '[{key: "dlv_01WARTET", at: "2026-11-20T09:00:00Z", text: $x}]')"
out="$(bykey dlv_01WARTET)"; rc=$?
expect "of a text rc cut, the half word does not count against the rest" "0 settle dlv_01WARTET --carried $ref" "$rc $(settles)"
rc_world; open_items '[{"key":"dlv_01WARTET","kind":"delivery","at":"2026-11-20T11:30:00Z","text":"X geprueft"}]'
out="$(bykey dlv_01WARTET)"; rc=$?
expect "a reference older than the input is refused, nothing settled" "1 " "$rc $(settles)"
rc_world
out="$(bykey dlv_01FREMD)"; rc=$?
expect "a key rc open does not show is refused" "1 " "$rc $(settles)"
rc_world; : > "$rcw/fail-open"
out="$(bykey dlv_01WARTET)"; rc=$?
expect "rc open failing: not checkable, the input stays open" "3 " "$rc $(settles)"
rc_world

echo "== the restore file takes the open inputs from rc open =="
new_world; rc_world
printf '## Step and todos\n\nx\n' > "$t/rendered.md"
restored() { # session -> the read file of a restore whose history list holds one input
  local v d="$t/proj/.agent/state/ticks/$1"
  v="$(inputs "$1" "$hum")"
  mkdir -p "$d"; cp "$v" "$d/cut-1.md"; cp "${v%.md}.json" "$d/cut-1.json"
  restore_list "$t/rendered.md" "$t/proj/$1-restore.md" > /dev/null 2>&1
  cat "$t/proj/$1-restore.md"
}
out="$(RC_SESSION=rcs_me restored s-with)"
check_contains "the open inputs are rc's" "dlv_01WARTET 2026-11-20T09:00 Bericht Reiher" "$out"
check_contains "  the list's own inputs are counted, not lost" "1 open inputs of the lists not shown here" "$out"
out="$(restored s-without)"
check_contains "without rc: a warning line" "Warning: rc open not available (no rc session" "$out"
check_contains "  and the list's input stands" "$sentence" "$out"

echo "== what a build closes itself is settled too, by how it was closed =="
rc_world; fresh_tx
v="$(inputs built "$msg" "$hum" "$msg")"
jq '.journal = [
    {seq: 1, box: "K1", how: "done", by: "tool", ref: "o/r#1", evidence: {kind: "carrier"}},
    {seq: 2, box: "K2", how: "done", by: "tool", ref: "settled", evidence: {kind: "settled", ref: "Slash-Befehl, kein Satz des Menschen"}},
    {seq: 3, box: "K3", how: "done", by: "tool", ref: "settled", evidence: {kind: "settled", ref: "rc answer msg_01X"}},
    {seq: 4, box: "K3", how: "expired", by: "tool"}]' < "${v%.md}.json" > "$t/closed.json"
built() { # seq before -> the settle calls
  rm -f "$rcw/calls"
  RC_SESSION=rcs_me bash -c '. "$1/lib/resolve.sh"; . "$1/lib/ticks.sh"; inbox_queue_closed "$2" "$3"; inbox_flush' _ \
    "$hooks" "$t/closed.json" "$1" 2> /dev/null
  settles
}
expect "found at a carrier is carried, answered done, a slash command is no receipt" \
  "settle dlv_01EIGEN --carried o/r#1;settle dlv_01EIGEN --done o/r#1" "$(built 0)"
expect "what stood before the build is not settled again, expired never" "" "$(built 3)"
echo 4 > "$rcw/fail-settle"
built 2 > /dev/null
absent_file "a key rc refuses for good does not wait" "$t/proj/.agent/state/ticks/inbox-settle.pending"
echo 124 > "$rcw/fail-settle"
expect "after a call without answer the rest waits unasked" "settle dlv_01EIGEN --carried o/r#1" "$(built 0)"
expect "  both wait" "2" "$(grep -c . "$t/proj/.agent/state/ticks/inbox-settle.pending")"

echo "== one flush has one time and asks rc once for what several settles share =="
pending="$t/proj/.agent/state/ticks/inbox-settle.pending"
flush() { # -> warnings; three waiting sentences
  rm -f "$rcw/calls"; mkdir -p "${pending%/*}"
  printf 'u:%s	--info	-	K%s
' "$u1" 1 "$u1" 2 "$u1" 3 > "$pending"
  RC_SESSION=rcs_me bash -c '. "$1/lib/resolve.sh"; . "$1/lib/ticks.sh"; inbox_flush' _ "$hooks" 2>&1
}
asked() { local n; n="$(grep -c "^$1 " "$rcw/calls" 2>/dev/null)"; echo "${n:-0}"; }
rc_world; fresh_tx; flush > /dev/null
expect "session, seat history and journal once, a settle each" "1 1 1 3"   "$(asked show) $(asked seat) $(asked log) $(asked settle)"
rc_world; echo 4 > "$rcw/fail-log"; flush > /dev/null
expect "a journal rc refuses is asked once, all three wait" "1 0 3"   "$(asked log) $(asked settle) $(grep -c . "$pending")"
rc_world; echo 124 > "$rcw/fail-log"; flush > /dev/null
expect "no answer for a journal: the rest waits unasked" "1 0 3"   "$(asked log) $(asked settle) $(grep -c . "$pending")"
rc_world
check_contains "no time left: a warning, all wait" "3 settles still wait for rc: the time of this run is up"   "$(TICKS_INBOX_BUDGET_S=0 flush)"
expect "  and rc is not asked" "0 0 3" "$(asked log) $(asked settle) $(grep -c . "$pending")"

echo "== wake-ups still open in the book are settled once, nothing else =="
wake='Stundenwecker: Seite pflegen'
whash="$(printf '%s' "$wake" | sha256sum)"; whash="${whash:0:16}"
wake_world() {
  rc_world; rm -rf "$t/proj/.agent"
  { jq -nc --arg c "$wake" '{type: "user", uuid: "w1", promptId: "pw", turnOrigin: "scheduled", message: {content: $c}}'
    line w2 pt "$wake"; } > "$t/wake.jsonl"
  jq -n --arg p "$(cygpath -m "$t/wake.jsonl" 2>/dev/null || echo "$t/wake.jsonl")"     '{session: {session: {seat: "dev-demo", runs: [{transcriptPath: $p}]}}}' > "$rcw/show.json"
  jq -n --arg h "$whash" '{entries: [("pw", "pt") | {kind: "input.recorded",
    data: {key: "snt_\(.)", kind: "sentence", promptId: ., textHash: $h}}]}' > "$rcw/log.json"
  open_items '[{"key":"snt_pw","kind":"sentence","text":"w"},{"key":"snt_pt","kind":"sentence","text":"w"}]'
}
done_mark="$t/proj/.agent/state/ticks/inbox-wakeups.done"
wake_world; RC_SESSION=rcs_me start resume > /dev/null
expect "a start settles the wake-up, never the same words typed" "settle snt_pw --info" "$(settles)"
rm -f "$rcw/calls"; RC_SESSION=rcs_me start resume > /dev/null
expect "  once only" "" "$(settles)"
wake_world; echo 7 > "$rcw/fail-settle"; RC_SESSION=rcs_me start resume > /dev/null
absent_file "a settle that failed leaves no done mark" "$done_mark"
rm -f "$rcw/fail-settle" "$rcw/calls"; RC_SESSION=rcs_me start resume > /dev/null
expect "  the next start settles it" "settle snt_pw --info" "$(settles)"
saved() { # source of a list build
  RC_SESSION=rcs_me bash -c '. "$1/lib/resolve.sh"; . "$1/lib/ticks.sh"; . "$1/lib/cutlist.sh"
    echo "{\"title\": \"x\", \"boxes\": []}" > "$2.spec"
    v="$(cutlist_reserve s-wake)" && cutlist_build "$v" "$2.spec" s-wake "$3" "" 0' _ "$hooks" "$t/save" "$1" > /dev/null 2>&1
  settles
}
wake_world
expect "a save settles it too" "settle snt_pw --info" "$(saved save)"
wake_world
expect "  a list built by a restore does not ask rc" "" "$(saved compact)"

finish
