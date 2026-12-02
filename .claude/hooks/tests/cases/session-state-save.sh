#!/usr/bin/env bash
# Hook suite section: session-state.sh save (SICHERN, ww3d/playbook#487) - boxes, cursor, ticks, warnings - and the
# summary instruction of save-compact-state.sh. The loss cases of the issue body ("Testfaelle fuer Frage 554")
# marked for part 1 stand in the session-state-save*.sh sections by number.
# Run alone: bash .claude/hooks/tests/cases/session-state-save.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../session-state-save-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../session-state-save-setup.sh"

echo "== session-state.sh save: what no carrier holds, the cursor, the check line (ww3d/playbook#487) =="
tx="$fix/ss1.jsonl"; fresh
{
  human 'Bitte den Hook so bauen, dass er nichts sperrt.'
  said 'Ich baue den Hook heute ohne Sperre und melde mich danach.'                         # case 1
  agent toolu_a1 'Fund des Helfers: die Datei lib/zahl.sh rechnet mit falschem Grenzwert.'  # case 2
  peer ctrl-x 'Hast du die Liste der offenen Punkte fuer #12 schon fertig?'                 # cases 5, 25
  human 'Das war schon wieder falsch, du hast den Traeger nicht gelesen.'                    # cases 11, 40
  said 'Vorschlag: die Liste in zwei Teile schneiden.'                                      # case 12
  said 'Sobald der Lauf steht, sage ich Bescheid.'                                           # case 16
  said 'Erledigt, Testbefehl bash run-tests.sh --jobs 4 ist gruen.'                          # case 18
  said 'Wir nehmen die zweite Variante mit dem Cursor.'                                      # case 31
  said 'Ich raeume die alten Klone morgen auf.'                                             # case 35
  said 'Ich schicke die Liste an ctrl-x.'                                     # case 20 (second to last answer)
  said 'Die Arbeit laeuft.'
  said 'Soll ich den Teil 2 gleich mitbauen?'
  human 'nein'                                                                              # case 34
  human 'Warum sperrt der Hook ueberhaupt etwas?'                                            # cases 27, 41
} > "$tx"
body ww3d_playbook_1 '## Open points
- [ ] something carried'
save --carrier ww3d/playbook#1 --transcript "$tx"
expect 'save: boxes open in a balanced list, exit 0' 0 "$rc"
check_contains 'save: the output names the open boxes and the tool' 'ticks.sh close <id>' "$out"
check_contains 'save: no cursor, it says it starts at line 1' 'no cursor: from line 1' "$out"
check_contains 'save: without the further channel it says so' 'further channel: not checked' "$out"
present_file 'case 33: the work list lies under .agent/state/ in the project' "$proj/.agent/state/ss1-save.md"
l="$(list)"
expect 'case 27: the unanswered question of the maintainer comes first' \
  '- [ ] L16 2026-11-12T1016Z open-question: Warum sperrt der Hook ueberhaupt etwas?' "$(grep -m 1 '^- \[' <<< "$l")"
check_contains 'case 1: an own promise is a box' 'promise: Ich baue den Hook heute ohne Sperre' "$l"
check_contains 'case 2: a finding only in a helper result is a box' 'helper: Fund des Helfers' "$l"
check_contains 'case 5 and 25: a peer question is a box with its sender' 'message: ctrl-x: Hast du die Liste' "$l"
check_not_contains 'case 25: the sender is never unknown' 'unknown' "$l"
check_contains 'case 11 and 40: a reproach of the maintainer is a box' 'human: Das war schon wieder falsch' "$l"
check_contains 'case 12: a proposal without a verb of time is a box' 'promise: Vorschlag: die Liste' "$l"
check_contains 'case 16: an announcement is a box' 'Sobald der Lauf steht, sage ich Bescheid.' "$l"
check_contains 'case 18: a done claim is a box' 'done: Erledigt, Testbefehl' "$l"
check_contains 'case 31: a decision in the chat is a box' 'decision: Wir nehmen die zweite Variante' "$l"
check_contains 'case 35: a cleanup promise is a box' 'promise: Ich raeume die alten Klone' "$l"
check_contains 'case 20: the promise in the second to last answer is a box' 'promise: Ich schicke die Liste an ctrl-x.' "$l"
check_not_contains 'save: a plain status sentence is no box' 'Die Arbeit laeuft' "$l"
check_contains 'case 34: a short answer stands with the question before it' 'human: nein (auf: Soll ich den Teil 2 gleich mitbauen?)' "$l"
check_contains 'save: an own question to the maintainer is a box' 'question: Soll ich den Teil 2' "$l"
present_file 'save: open boxes in a balanced list still write the state file with the cursor' "$proj/.agent/state/ss1.json"

# A sentence of the maintainer without a carrier is a box, save ends with 0 all the same (ww3d/playbook#750); once the
# carrier holds it, the box ends.
tx2="$fix/ss2.jsonl"; fresh
{ human 'Die Hooks muessen auch unter Linux ohne pwsh laufen, das ist Pflicht.'; said 'Die Arbeit laeuft.'; } > "$tx2"
body ww3d_playbook_2 '## Open points'
SS_SESSION=ss2 save --carrier ww3d/playbook#2 --transcript "$tx2"
expect 'held: the uncarried sentence stays open, save ends with 0' 0 "$rc"
check_contains 'held: it stands as an open box' '- [ ] L1 2026-11-12T1001Z human: Die Hooks muessen auch unter Linux' "$(SS_SESSION=ss2 list)"
body ww3d_playbook_2 '## Open points
- [ ] Mensch: "Die Hooks muessen auch unter Linux ohne PWSH laufen - das ist Pflicht!"'
SS_SESSION=ss2 save --carrier ww3d/playbook#2 --transcript "$tx2"
expect 'held: carried in the body (case, umlauts and marks aside), save ends with 0' 0 "$rc"
expect 'held: carried in the body, its box is no longer open' 0 "$(SS_SESSION=ss2 list | grep -c '^- \[ \]')"
check_contains 'held: the check line is printed' "checked: " "$out"
check_contains 'held: the check line names the cursor' "cursor: $tx2 L2 00000002-aaaa" "$out"
st="$(cat "$proj/.agent/state/ss2.json" 2>/dev/null)"
expect 'held: the state file keeps the cursor line' 2 "$(jq -r '.cursor.line' <<< "$st")"
expect 'held: the state file keeps the cursor uuid' 00000002-aaaa-4bbb-8ccc-dddddddddddd "$(jq -r '.cursor.uuid' <<< "$st")"
expect 'held: the state file keeps the size the save saw' "$(($(wc -c < "$tx2")))" "$(jq -r '.cursor.bytes' <<< "$st" | tr -d '\r')"
check_contains 'held: the state file keeps the check line' 'checked: ' "$(jq -r '.checkLine' <<< "$st")"
expect 'held: the state file names the carriers the restore asks the forge about' 'ww3d/playbook#2' "$(jq -r '.carriers | join(",")' <<< "$st" | tr -d '\r')"
check_contains 'held: the state file keeps checkedAt to the second, the start of what changed' \
  "$(jq -r '.checked' <<< "$st" | tr -d '\r' | cut -c1-10)T" "$(jq -r '.checkedAt' <<< "$st")"
expect 'held: checkedAt is an ISO time to the second' 1 \
  "$([[ $(jq -r '.checkedAt' <<< "$st" | tr -d '\r') =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] && echo 1 || echo 0)"
absent_file 'held: save leaves no mark in the gate folder' "$cs_gate/ss2-cross-check-mark"

# The cursor: after the saved uuid; by line where the uuid is gone; from 1 where neither holds. Every balanced save
# moves it on, so the save of ss2b leaves it on L3 (ww3d/playbook#750).
tx_n=2; { cat "$tx2"; human 'Neue Bitte nach der Sicherung: die Doku kuerzen.'; } > "$fix/ss2b.jsonl"
SS_SESSION=ss2 save --carrier ww3d/playbook#2 --transcript "$fix/ss2b.jsonl"
check_contains 'cursor: it starts after the saved uuid' 'cursor: after L2 (uuid 00000002-' "$out"
check_not_contains 'cursor: the saved range is not listed again' 'Linux' "$(SS_SESSION=ss2 list)"
check_contains 'case 26: what came after the cursor is listed' 'human: Neue Bitte nach der Sicherung' "$(SS_SESSION=ss2 list)"
sed 's/00000003-aaaa/0000000x-aaaa/' "$fix/ss2b.jsonl" > "$fix/ss2c.jsonl"
SS_SESSION=ss2 save --carrier ww3d/playbook#2 --transcript "$fix/ss2c.jsonl"
check_contains 'cursor: without its uuid it goes by the line number' 'uuid not found, after L3 by line number' "$out"
head -n 1 "$fix/ss2c.jsonl" > "$fix/ss2d.jsonl"
SS_SESSION=ss2 save --carrier ww3d/playbook#2 --transcript "$fix/ss2d.jsonl"
check_contains 'cursor: neither found, it starts at line 1 and says so' 'cursor not found in the transcript: from line 1' "$out"

# The work list is a list of ticks.sh: a tick set by hand counts as open, only the tool closes a box, and a new save
# keeps what the tool closed.
tx3="$fix/ss3.jsonl"; fresh; { said 'Ich trage den Fund nach.'; said 'Ich melde mich bei ctrl-x.'; } > "$tx3"
body ww3d_playbook_3 'nichts'
SS_SESSION=ss3 save --carrier ww3d/playbook#3 --transcript "$tx3"
expect 'tick: two boxes open first' 2 "$(SS_SESSION=ss3 list | grep -c '^- \[ \]')"
present_file 'tick: the work list has the list of its cut' "$proj/.agent/state/ticks/ss3/cut-1.json"
sed -i -e 's/^- \[ \] \(K1 .*\)$/- [x] \1 -> https:\/\/example.invalid\/1/' -e 's/^- \[ \] \(K2 .*\)$/- [x] \1/' "$proj/.agent/state/ss3-save.md"
SS_SESSION=ss3 save --carrier ww3d/playbook#3 --transcript "$tx3"
expect 'tick: a tick set by hand counts as open, exit 0' 0 "$rc"
expect 'tick: both boxes open again after the hand ticks' 2 "$(SS_SESSION=ss3 list | grep -c '^- \[ \]')"
check_contains 'tick: two own promises open, the output names the own pending list' 'ticks.sh pending --own' "$out"
ss_close ss3 'der Fund steht noch nicht am Traeger' K1 K2
SS_SESSION=ss3 save --carrier ww3d/playbook#3 --transcript "$tx3"
expect 'tick: every box closed with the tool, exit 0' 0 "$rc"
check_contains 'tick: the check line names the unchecked boxes' ' · unchecked: 2' "$out"
expect 'tick: the closings of the tool stay over a new save' 2 "$(SS_SESSION=ss3 list | grep -c '^- \[u\]')"

# Warnings on the open points of a named carrier, the exit unchanged.
long="$(printf 'x%.0s' $(seq 1 650))"
body ww3d_playbook_9 "## Open points
- [ ] $long
- [ ] Punkt A. Stand 2026-11-01: halb fertig
- [ ] Punkt B mit Zitat \"Stand der Dinge\"
- [x] Punkt C, Nachtrag erledigt
## Next"
SS_SESSION=ss6 save --carrier ww3d/playbook#9 --transcript "$tx2"
check_contains 'warn: an open point over 600 characters' 'open point over 600 characters' "$out"
check_contains 'warn: an open point that appends history' 'appends history: - [ ] Punkt A' "$out"
check_not_contains 'warn: history inside a quote is no finding' 'Punkt B' "$out"
check_not_contains 'warn: a ticked box is no finding' 'Punkt C' "$out"
expect 'warn: the warnings keep the exit 0' 0 "$rc"

# A closing holds only for its own box: two promises on one line are two boxes, each closed on its own.
tx12="$fix/ss12.jsonl"; fresh
{ said 'Ich baue den Zaehler morgen. Ich teste den Zaehler heute.'; said 'Ich mappe a -> b im Hook morgen.'; } > "$tx12"
SS_SESSION=ss12 save --transcript "$tx12"
expect 'tick: three boxes open first' 3 "$(SS_SESSION=ss12 list | grep -c '^- \[ \]')"
ss_close ss12 'der Zaehler kommt mit dem naechsten Schritt' \
  "$(grep -F 'Ich baue den Zaehler morgen.' "$proj/.agent/state/ss12-save.md" | grep -oE 'K[0-9]+' | head -n 1)"
SS_SESSION=ss12 save --transcript "$tx12"
l="$(SS_SESSION=ss12 list)"
expect 'tick: a second promise on the same line stays open, exit 0' 0 "$rc"
check_contains 'tick: the closed promise stays closed' '- [u] L1 2026-11-12T1001Z promise: Ich baue den Zaehler morgen.' "$l"
check_contains 'tick: the other promise of that line is still a box' '- [ ] L1 2026-11-12T1001Z promise: Ich teste den Zaehler heute.' "$l"
check_contains 'tick: an arrow inside the box text stays open' '- [ ] L2 2026-11-12T1002Z promise: Ich mappe a -> b' "$l"

echo "== save-compact-state.sh: the instruction for the summary (ww3d/playbook#487) =="
sc() { save_event "$1" "$2" "$proj" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" bash "$save_cs" 2>&1; }
out="$(sc ss1 "$tx")"; rc=$?
expect 'summary: exit 0' 0 "$rc"
check_contains 'summary: it asks to keep open questions and open entries verbatim' 'Behalte woertlich jede offene Frage an den Menschen und jeden offenen Eintrag ohne Traeger' "$out"
check_contains 'summary: own sentences carry no duty' 'eigene Saetze tragen keine Pflicht' "$out"
check_contains 'summary: it names the work list with its path' "$proj/.agent/state/ss1-save.md" "$out"
check_contains 'summary: the open question stands with its key and text' \
  '- 00000016-aaaa-4bbb-8ccc-dddddddddddd:open-question:0 Warum sperrt der Hook' "$out"
check_not_contains 'summary: an own promise stands not as a line, it carries no duty' \
  ':promise:0 Ich baue den Hook heute' "$out"
check_contains 'summary: own sentences stand as a number' 'eigene Saetze offen, ohne Pflicht: bash .claude/hooks/ticks.sh pending --own' "$out"
check_contains 'summary: a message box stands too, of any kind' '- 00000005-aaaa-4bbb-8ccc-dddddddddddd:message:0 ctrl-x: Hast du' "$out"
out="$(sc ss2 "$tx2")"
check_contains 'summary: it names the check line of the last save' "checked: " "$out"
check_contains 'summary: the check line carries the cursor' "cursor: " "$out"
for _ in $(seq 1 60); do printf -- '- [ ] L1 2026-11-12T1001Z promise: %s\n' "$(printf 'y%.0s' $(seq 1 300))"; done > "$proj/.agent/state/ss11-save.md"
out="$(sc ss11 "$tx")"
if [ ${#out} -lt 10000 ]; then ok 'summary: it stays under 10,000 characters' "${#out}"; else bad 'summary: under 10,000 characters' "${#out}" '< 10000'; fi
# The rest over the limit counts cut-list.sh; a work list written by hand is no list of a cut.
check_not_contains 'summary: a work list written by hand is not read' 'yyyyyyyyyy' "$out"
# Every balanced save writes the state file, open boxes or not; ss11 never saved.
check_contains 'summary: without a save it says so' 'keine Sicherung' "$out"

# A save names the leftovers it swept in the line of its cut (ww3d/playbook#767).
tx12="$fix/ss12.jsonl"; human 'Bitte pruefe den Lauf.' > "$tx12"
mkdir -p "$proj/.agent/state/ticks/ss12"; touch -d '2000-01-01' "$proj/.agent/state/ticks/ss12/y.tmp"
SS_SESSION=ss12 save --transcript "$tx12"
expect 'sweep: the line of the cut in cuts.jsonl counts the swept leftovers' 1 \
  "$(jq -s 'map(select(.session == "ss12")) | last.swept' "$proj/.agent/state/cuts.jsonl" | tr -d '\r')"

out="$(sc ss2 "$tx2")"
check_contains 'summary: it names the next save call with transcript and session id' \
  "session-state.sh save --transcript '$tx2' --session ss2" "$out"
finish
