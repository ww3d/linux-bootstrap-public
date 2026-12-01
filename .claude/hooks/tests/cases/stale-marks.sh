#!/usr/bin/env bash
# Hook suite section: the state check of an open carrier box reads only the references behind a carrier mark
# (ww3d/playbook#750, decision 14); a number only in the text gives no stale box, the pair file is checked as before.
# Run alone: bash .claude/hooks/tests/cases/stale-marks.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text and commands as text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../save-restore-gaps-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save-restore-gaps-setup.sh"

# The forge: the carrier o/r#1, the merged o/r#3 and ww3d/playbook#756; the channel: four answered questions.
marks_world() {
  jq -n --argjson i1 "$(node 'o/r#1' Issue OPEN 'Traeger')" --argjson i3 "$(node 'o/r#3' PullRequest MERGED 'drei')" \
    --argjson p "$(node 'ww3d/playbook#756' PullRequest MERGED 'Zitat')" \
    '{user: "bot", issues: {"o/r#1": $i1, "o/r#3": $i3, "ww3d/playbook#756": $p}, commits: {}, search: []}' > "$GH_DOUBLE_WORLD"
  rm -f "$GH_DOUBLE_WORLD".down "$GH_DOUBLE_WORLD".down-path "$GH_DOUBLE_WORLD".calls
  jq -n '[125, 1047, 1850, 2071] | map({key: "q\(.)", value: {status: "beantwortet", erstelltAm: "2026-11-20T10:30:00Z",
    issue: "o/r#1", nachrichten: [{at: "2026-11-20T11:05:00Z", von: "Mensch", text: "ja"}]}}) | from_entries' > "$g/channel.json"
}
# The stale boxes of a carrier body with these open boxes, as the save builds them (state_stale_lines, state_stale).
stale_of() { # name, open boxes...
  local d="$g/marks-$1" b; shift
  rm -rf "$d"; mkdir -p "$d"
  { printf 'Traeger\n\n## Open points\n\n'; for b in "$@"; do printf -- '- [ ] %s\n' "$b"; done; } > "$d/o_r_1.md"
  rm -rf "$STATE_CACHE_DIR"
  (cd "$g/proj" && PATH="$g/bin:$PATH" PLAYBOOK_CARRIER_TEXT_CMD="bash $g/channel.sh" bash -c \
    ". '$hooks/lib/state.sh'; state_stale_lines '$d' '' o/r#1 > '$d/lines.jsonl'; state_stale '$d/lines.jsonl' '$d'") | jq -r '.text' | tr -d '\r'
}

echo "== stale: a number only in the text of an open box gives no stale box (ww3d/playbook#750) =="
marks_world
paar='Paarsuche von session-state.sh save ordnet fremde Meldungen einer Stelle zu: 37 von 48 Paaren zeigten auf dieselbe Stelle in ww3d/playbook#756 ohne Bezug zum Kandidaten. Auch alte, erledigte Fragen bekommen Kandidaten ohne Bezug, etwa q125 und q1047; Zusagen landen bei q1850. Leck-Platz (q2071 a) in Bau, offen.'
out="$(stale_of paar "$paar")"
expect 'the box "Paarsuche" with q125, q1047, q1850, q2071 and ww3d/playbook#756 as examples: no stale box' '' "$out"

echo "== stale: the same number behind a carrier mark gives the stale box as before =="
out="$(stale_of arrow "Paarsuche offen -> ww3d/playbook#756")"
expect 'behind "->": the stale box' 'Paarsuche offen -> ww3d/playbook#756 — ww3d/playbook#756 ist MERGED (Stand 2026-11-20T11:30:00Z)' "$out"
out="$(stale_of marks \
  'Draft offen; Own PR: #3' \
  'Foreign repo only: ww3d/playbook#756, Review offen' \
  'Fix getragen in ww3d/playbook#756, offen' \
  'Paare offen, haengt an q1850' \
  'Abnahme wartet auf q2071' \
  'Plan offen nach Frage 1047' \
  'Wartet auf q125 und o/r#3, offen')"
check_contains 'behind "Own PR:": "#3" of the carrier'"'"'s repo' 'Draft offen; Own PR: #3 — o/r#3 ist MERGED' "$out"
check_contains 'behind "Foreign repo only:"' 'Foreign repo only: ww3d/playbook#756, Review offen — ww3d/playbook#756 ist MERGED' "$out"
check_contains 'behind "getragen in"' 'Fix getragen in ww3d/playbook#756, offen — ww3d/playbook#756 ist MERGED' "$out"
check_contains 'behind "haengt an"' 'Paare offen, haengt an q1850 — q1850 ist beantwortet' "$out"
check_contains 'behind "wartet auf"' 'Abnahme wartet auf q2071 — q2071 ist beantwortet' "$out"
check_contains 'behind "nach Frage"' 'Plan offen nach Frage 1047 — q1047 ist beantwortet' "$out"
check_contains 'a mark at the start of a box, capitalised: every reference up to the sentence end' \
  'Wartet auf q125 und o/r#3, offen — q125 ist beantwortet' "$out"
check_contains '  and the second one' 'Wartet auf q125 und o/r#3, offen — o/r#3 ist MERGED' "$out"
expect 'one stale box a mark and reference, no other' 8 "$(printf '%s\n' "$out" | grep -c .)"

echo "== stale: a mark reaches up to the next ';' or the sentence end =="
out="$(stale_of ends 'Paare offen -> q125; Beispiel q1047' 'Erledigt -> q1850. Beispiel q2071 offen' 'Plan-Abgleich offen->q2071')"
check_contains 'up to ";": the reference behind the mark' 'Paare offen -> q125; Beispiel q1047 — q125 ist beantwortet' "$out"
check_not_contains 'past ";": the example is no box' 'q1047 ist' "$out"
check_contains 'up to the sentence end: the reference behind the mark' 'Erledigt -> q1850. Beispiel q2071 offen — q1850 ist beantwortet' "$out"
check_not_contains 'past the sentence end: the example is no box' 'Beispiel q2071 offen — q2071 ist' "$out"
check_contains '"->" without spaces is a mark too' 'Plan-Abgleich offen->q2071 — q2071 ist beantwortet' "$out"
out="$(stale_of word 'Stand offen, abhaengt an ww3d/playbook#756')"
expect 'a mark inside a word is none' '' "$out"

echo "== stale: the lines of the pair file are checked as before =="
printf 'L7 human: Bau weiter => o/r#1 (exact): Beispiel ww3d/playbook#756 noch offen\n' > "$g/marks-pairs.txt"
mkdir -p "$g/marks-pf"; rm -rf "$STATE_CACHE_DIR"
out="$( (cd "$g/proj" && PATH="$g/bin:$PATH" PLAYBOOK_CARRIER_TEXT_CMD="bash $g/channel.sh" bash -c \
  ". '$hooks/lib/state.sh'; state_stale_lines '$g/marks-pf' '$g/marks-pairs.txt' > '$g/marks-pf/lines.jsonl'
   state_stale '$g/marks-pf/lines.jsonl' '$g/marks-pf'") | jq -r '.text' | tr -d '\r')"
expect 'a pair line: a number in the text without a mark still gives the stale box' \
  'Beispiel ww3d/playbook#756 noch offen — ww3d/playbook#756 ist MERGED (Stand 2026-11-20T11:30:00Z)' "$out"
expect 'the plain pairs leave out a judged pair line as before' '' "$(bash -c ". '$hooks/lib/state.sh'; state_pairs_plain" < "$g/marks-pairs.txt" | tr -d '\r')"

finish
