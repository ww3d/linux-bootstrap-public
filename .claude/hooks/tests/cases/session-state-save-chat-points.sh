#!/usr/bin/env bash
# Hook suite section: session-state.sh save - recall over the marked fixture, the points only in the chat, the
# pair file and the gaps of state (ww3d/playbook#487).
# Run alone: bash .claude/hooks/tests/cases/session-state-save-chat-points.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../session-state-save-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../session-state-save-setup.sh"

# Recall over the marked fixture (REQ-029 of the spec): every marked line is a box; the value goes to the PR body.
mtx="$fix/ss-marked.jsonl"; marked=0; fresh
{
  while IFS='|' read -r who text; do
    case "$who" in H) human "$text" ;; A|a) said "$text" ;; esac
  done < "$here/session-state-marked.txt"
} > "$mtx"
SS_SESSION=ssm save --transcript "$mtx"
l="$(SS_SESSION=ssm list)"; found=0; noise=0
while IFS='|' read -r who text; do
  case "$who" in
    H|A) marked=$((marked + 1)); [[ $l == *"$text"* ]] && found=$((found + 1)) ;;
    a) [[ $l == *"$text"* ]] && noise=$((noise + 1)) ;;
  esac
done < "$here/session-state-marked.txt"
echo "  recall: $found of $marked marked lines listed; $noise unmarked lines listed"
if [ $((found * 100)) -ge $((marked * 90)) ]; then ok 'recall: at least 90 percent of the marked lines are boxes' "$found/$marked"
else bad 'recall: at least 90 percent of the marked lines are boxes' "$found/$marked" '>= 90 percent'; fi

echo "== session-state.sh save: ten points only in the chat, the pair file (ww3d/playbook#487) =="
# Ten points that stand only in the chat - a finding, an own promise and a reproach among them: each is a box,
# and save ends with 0 while its balance holds, open boxes or not; its output counts the open ones (ww3d/playbook#750).
tx20="$fix/ss20.jsonl"; fresh
{
  human 'Das ist schon wieder falsch, du liest die Traeger nicht.'
  agent toolu_c1 'Befund: der Zaehler in lib/zahl.sh zaehlt jede Zeile doppelt.'
  said 'Der Pfad in run-tests.sh ist behoben und gepusht.'
  said 'Ich baue den Zaehler morgen neu.'
  said 'Wir nehmen die Variante mit dem Cursor.'
  peer ctrl-z 'Bitte den Lauf vor dem Merge wiederholen.'
  human 'Halt, bitte nicht mergen bevor der Lauf gruen ist.'
  said 'Den Schalter fuer die Sperre baue ich doch nicht.'
  notice 'Der Helfer fand drei tote Links im Handbuch.'
  said 'Soll ich die Liste der Faelle kuerzen?'
} > "$tx20"
body ww3d_playbook_20 '## Open points'
SS_SESSION=ss20 save --carrier ww3d/playbook#20 --transcript "$tx20"
expect 'ten chat points: open boxes in a balanced list, save ends with 0' 0 "$rc"
check_contains 'ten chat points: the output names the open boxes and the tool' ' open in ' "$out"
expect 'ten chat points: each is a box' 10 "$(SS_SESSION=ss20 list | grep -c '^- \[ \]')"
l="$(SS_SESSION=ss20 list)"
check_contains 'ten chat points: the reproach of the maintainer is a box' 'human: Das ist schon wieder falsch' "$l"
check_contains 'ten chat points: the finding of a helper is a box' 'helper: Befund: der Zaehler' "$l"
check_contains 'ten chat points: the own promise is a box' 'promise: Ich baue den Zaehler morgen neu.' "$l"
expect 'ten chat points: no pair while no carrier holds one' 0 "$(wc -l < "$proj/.agent/state/ss20-pairs.md" | tr -d ' ')"
# Five go to the carrier, five are closed with the tool.
body ww3d_playbook_20 '## Open points
- [ ] Mensch: Das ist schon wieder falsch, du liest die Traeger nicht.
- [ ] Befund: der Zaehler in lib/zahl.sh zaehlt jede Zeile doppelt.
- [ ] Ich baue den Zaehler morgen neu.
- [ ] ctrl-z: Bitte den Lauf vor dem Merge wiederholen.
- [ ] Halt, bitte nicht mergen bevor der Lauf gruen ist.'
SS_SESSION=ss20 save --carrier ww3d/playbook#20 --transcript "$tx20"
expect 'ten chat points: five carried, five still open, exit 0' 0 "$rc"
expect 'ten chat points: five boxes left' 5 "$(SS_SESSION=ss20 list | grep -c '^- \[ \]')"
ss_close ss20 'steht nur im Chat, kein Traeger noetig'
SS_SESSION=ss20 save --carrier ww3d/playbook#20 --transcript "$tx20"
expect 'ten chat points: every point carried or closed with the tool, exit 0' 0 "$rc"
expect 'ten chat points: every point carried or closed with the tool, no box open' 0 "$(SS_SESSION=ss20 list | grep -c '^- \[ \]')"
check_not_contains 'ten chat points: nothing open, no line of open boxes' ' open in ' "$out"
# The pair file: a line per carried candidate, with the carrier line that holds it.
pairs="$(cat "$proj/.agent/state/ss20-pairs.md" 2>/dev/null)"
expect 'pairs: one line per carried candidate' 5 "$(grep -c ' => ww3d/playbook#20 (exact): ' <<< "$pairs")"
check_line 'pairs: line, kind, candidate, carrier and the carrier line' \
  'L5 promise: Ich baue den Zaehler morgen neu. => ww3d/playbook#20 (exact): - [ ] Ich baue den Zaehler morgen neu.' "$pairs"
check_contains 'pairs: a message pairs with its sender' 'message: ctrl-z: Bitte den Lauf vor dem Merge wiederholen. => ww3d/playbook#20 (exact): ' "$pairs"
check_not_contains 'pairs: a closed box is no pair' 'Variante mit dem Cursor' "$pairs"
# Rebuilt each run: a candidate the carrier no longer holds leaves the pair file; no older copy stays behind. The box
# the carrier held ended there and does not come back (ww3d/playbook#727).
body ww3d_playbook_20 '## Open points
- [ ] Mensch: Das ist schon wieder falsch, du liest die Traeger nicht.
- [ ] Befund: der Zaehler in lib/zahl.sh zaehlt jede Zeile doppelt.
- [ ] ctrl-z: Bitte den Lauf vor dem Merge wiederholen.
- [ ] Halt, bitte nicht mergen bevor der Lauf gruen ist.'
rm -f "$proj/.agent/state/ss20.json"
SS_SESSION=ss20 save --carrier ww3d/playbook#20 --transcript "$tx20"
pairs="$(cat "$proj/.agent/state/ss20-pairs.md" 2>/dev/null)"
expect 'rebuilt: four pairs after the carrier dropped one' 4 "$(grep -c ' => ' <<< "$pairs")"
check_not_contains 'rebuilt: the dropped pair is gone' 'Ich baue den Zaehler morgen neu. =>' "$pairs"
check_not_contains 'rebuilt: the candidate the carrier held is no box again' 'Ich baue den Zaehler morgen neu.' \
  "$(SS_SESSION=ss20 list)"
expect 'rebuilt: no older copy of the files under .agent/state/' 'ss20-pairs.md ss20-save.md ss20.json' \
  "$(cd "$proj/.agent/state" && echo ss20*)"
# A pair line keeps each side to 400 characters.
long_s="Der lange Satz $(printf 'wort%.0s ' $(seq 1 120))endet hier."
tx21="$fix/ss21.jsonl"; fresh; human "$long_s" > "$tx21"
body ww3d_playbook_21 "$long_s"
SS_SESSION=ss21 save --carrier ww3d/playbook#21 --transcript "$tx21"
pl="$(head -n 1 "$proj/.agent/state/ss21-pairs.md" 2>/dev/null)"
cand="${pl%% => *}"; cand="${cand#L1 human: }"; spot="${pl#* => ww3d/playbook#21 (exact): }"
expect 'pairs: a long candidate is cut to 400 characters' 400 "${#cand}"
expect 'pairs: a long carrier line is cut to 400 characters' 400 "${#spot}"

# Gaps of state, rebuilt from the four types of the instance's report (ww3d/playbook#487): a plan line with an old
# state, an own comment with a wrong attribution, a promise without a delivery proof, a halt only in the chat.
# Ten cases; each stands afterwards as a pair (the pair helper judges it) or as a box, none drops out.
tx22="$fix/ss22.jsonl"; fresh
ss22=(
  'Stand: der Abgleich der Traeger ist fertig, die Liste fehlt noch.'
  'Stand: Teil 1 ist gemergt, Teil 2 laeuft im Web.'
  'Stand: die Doku ist eingetragen, der Index fehlt noch.'
  'Der Mensch hat die Variante b fuer den Export entschieden.'
  'Entschieden hat ctrl-x: der Cursor bleibt bei der uuid.'
  'Ich melde den Stand an ctrl-x sobald der Lauf gruen ist.'
  'Ich trage den Beleg in PR 31 nach, sobald der Lauf steht.'
  'Wir schicken die Liste heute an den Controller.'
  'Halt, den Merge von PR 30 bitte stoppen.'
  'Stopp, kein Push auf main bis morgen frueh.'
)
{ for i in 0 1 2 3 4 5 6 7; do said "${ss22[$i]}"; done; human "${ss22[8]}"; human "${ss22[9]}"; } > "$tx22"
body ww3d_playbook_22 "## Plan
- [ ] ${ss22[0]}
- [ ] ${ss22[1]}
- [ ] ${ss22[2]}
## Kommentar
${ss22[3]} ${ss22[4]}
## Zusagen
- ${ss22[5]}
- ${ss22[6]}
- ${ss22[7]}"
SS_SESSION=ss22 save --carrier ww3d/playbook#22 --transcript "$tx22"
pairs="$(cat "$proj/.agent/state/ss22-pairs.md" 2>/dev/null)"; l="$(SS_SESSION=ss22 list)"
for i in "${!ss22[@]}"; do
  if [ "$i" -lt 8 ]; then check_contains "state gaps: case $((i + 1)) stands as a pair" "${ss22[$i]} => ww3d/playbook#22 (exact): " "$pairs"
  else check_contains "state gaps: case $((i + 1)), a halt only in the chat, stands as a box" "- [ ] L$((i + 1)) " "$(grep -F "${ss22[$i]}" <<< "$l")"; fi
done
expect 'state gaps: eight pairs and two boxes, none drops out' '8 2' \
  "$(grep -c ' => ' <<< "$pairs") $(grep -c '^- \[ \]' <<< "$l")"

finish
