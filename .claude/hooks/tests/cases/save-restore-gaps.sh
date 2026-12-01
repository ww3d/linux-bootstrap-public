#!/usr/bin/env bash
# Hook suite section: the gaps of save and restore (ww3d/playbook#672) - the state check of the references and the
# save window.
# Run alone: bash .claude/hooks/tests/cases/save-restore-gaps.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text and commands as text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../save-restore-gaps-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save-restore-gaps-setup.sh"

echo "== save: the state of every reference in the pairs and open boxes (ww3d/playbook#672) =="
new_world
ss s1 save --carrier 'o/r#1' --transcript "$tx" --session s1
expect 'stale: a box that contradicts its reference is an open entry, the balanced save ends with 0' 0 "$rc"
check_contains 'stale: "offen" beside a merged pull request is a box' 'stale: Draft -> o/r#3 offen, wartet auf Review — o/r#3 ist MERGED (Stand 2026-11-20T11:30:00Z)' "$(wl s1)"
check_contains 'stale: "#N" belongs to the repo of its carrier' 'stale: Own PR: #3 laeuft noch — o/r#3 ist MERGED' "$(wl s1)"
check_contains 'stale: "Frage N" waits on an answered question' 'stale: offen, wartet auf Frage 900 — q900 ist beantwortet (Stand 2026-11-20T11:05:00Z)' "$(wl s1)"
check_not_contains 'stale: an open issue that says open is no box' 'o/r#2 ist' "$(wl s1)"
check_not_contains 'stale: a ticked box is not checked' 'gemergt —' "$(wl s1)"
expect 'stale: one resolve_snapshot a save (one GraphQL call)' 1 "$(grep -c '^api graphql' "$GH_DOUBLE_WORLD.calls")"
# A stand box of the save list closes like the one of the restore file (ww3d/playbook#734): at a carrier of the save,
# once the stand check finds no contradiction there; the whole line is no core a reference could hold.
sb() { # box id, reference -> out, rc of a close in a tool call of its own
  ticks_tx_call "toolu_sb$RANDOM$RANDOM" "$g/sb-tool.jsonl"
  # The close one second after the list, not by the real clock: evidence of the list's own second does not count.
  local now; now="$(jq -r '.created | fromdate + 1 | todate' "$(wlc_side s1)")"
  out="$(cd "$g/proj" && PATH="$g/bin:$PATH" TMPDIR="$g/tmp" CLAUDE_PROJECT_DIR="$g/proj" TICKS_TRANSCRIPT="$g/sb-tool.jsonl" TICKS_NOW="$now" \
    PLAYBOOK_CARRIER_TEXT_CMD="bash $g/channel.sh" bash "$hooks/ticks.sh" close "$1" erledigt "$2" --list "$g/proj/.agent/state/s1-save.md" 2>&1)"; rc=$?
}
sbk="$(wl s1 | grep -F 'stale: Draft -> o/r#3 offen' | grep -o -E '^- \[ \] K[0-9]+' | cut -d' ' -f4)"
sb "$sbk" 'o/r#2'
expect 'stand box of the save list: a reference that is no carrier of the save is refused' 1 "$rc"
check_contains '  it names the carriers of the save' 'no carrier of the last save: o/r#1' "$out"
sb "$sbk" 'o/r#1'
expect 'stand box of the save list: refused while the contradiction stands at the carrier' 1 "$rc"
check_contains '  it names the contradiction' 'the contradiction stands at o/r#1' "$out"
jq '.issues["o/r#1"].body |= (sub("- \\[ \\] Draft -> o/r#3 offen, wartet auf Review\n"; "") | sub("- \\[ \\] Own PR: #3 laeuft noch\n"; ""))' "$GH_DOUBLE_WORLD" > "$g/w.tmp" \
  && mv "$g/w.tmp" "$GH_DOUBLE_WORLD"; rm -rf "$STATE_CACHE_DIR"
sb "$sbk" 'o/r#1'
expect 'stand box of the save list: the line fixed at the carrier, the box closes' 0 "$rc"
check_contains '  the box is ticked' "- [x] $sbk " "$(wlc s1)"
# The forge cannot answer the state: no box and no green, the check line says how many were not checked.
new_world; printf 'graphql' > "$GH_DOUBLE_WORLD.down-path"; echo '{}' > "$g/channel.json"
ss s2 save --carrier 'o/r#1' --transcript "$tx" --session s2
expect 'not checked: no box, exit 0' 0 "$rc"
check_contains 'not checked: the check line counts them' 'stale check: 3 not checked (' "$out"
check_contains 'not checked: it stands in the state file' 'stale check: 3 not checked' "$(cat "$g/proj/.agent/state/s2.json")"
# The number of a message in a thread names no issue; a reference beside it still counts.
jd() { bash -c ". '$hooks/lib/state.sh'; jq -n -r --arg t \"\$1\" \"\$state_stale_defs\"' \$t | judged(\"o/r\") | join(\" \")'" _ "$1"; }
expect 'stale: "Nachricht #10 und #11" names no issue' 'q1410' "$(jd 'Abnahme in q1410 Nachricht #10 und #11 (offen)')"
expect 'stale: "(Nachricht #2)" names no issue' '' "$(jd 'Rueckfrage beantwortet (Nachricht #2), Frage wieder offen')"
expect 'stale: "Nachfrage #2", "Verlauf #1" and "message #3" name none, "#7" does' 'o/r#7' \
  "$(jd 'Nachfrage #2: offen, Verlauf #1, message #3, #7 offen')"
# The pair file: a pair whose carrier line a pattern judges is left to the state check.
new_world
fresh
{ human 'Draft -> o/r#3 offen, wartet auf Review'; human 'Ich schreibe den Text des Traegers neu.'; } > "$g/s3.jsonl"
jq --arg b "$carrier_body
- [ ] Ich schreibe den Text des Traegers neu." '.issues["o/r#1"].body = $b' "$GH_DOUBLE_WORLD" > "$g/w" && mv "$g/w" "$GH_DOUBLE_WORLD"
ss s3 save --carrier 'o/r#1' --transcript "$g/s3.jsonl" --session s3
pf="$(cat "$g/proj/.agent/state/s3-pairs.md" 2>/dev/null)"
check_not_contains 'pairs: a pair with a status word is not in the pair file' 'wartet auf Review' "$pf"
check_contains 'pairs: a plain pair stays' 'Ich schreibe den Text des Traegers neu' "$pf"
# Many references with long names: more than a Windows command line holds, every one judged.
long='an-owner-with-a-rather-long-name/a-repository-with-a-long-name'
jq -n --arg o "$long" '{user: "bot", commits: {}, search: [], issues: ([range(1; 701)] | map({key: "\($o)#\(.)",
  value: {__typename: "PullRequest", id: "I\(.)", state: "MERGED", updatedAt: "2026-11-20T11:30:00Z", body: "x"}}) | from_entries)}' \
  > "$GH_DOUBLE_WORLD"; rm -f "$GH_DOUBLE_WORLD".calls
jq -n -c --arg o "$long" 'range(1; 701) | {l: 0, ts: "-", repo: "o/r", text: "Draft \($o)#\(.) offen"}' > "$g/many.jsonl"
mkdir -p "$g/many"; many="$(PATH="$g/bin:$PATH" bash -c ". '$hooks/lib/state.sh'; state_stale '$g/many.jsonl' '$g/many'" | grep -c .)"
expect 'stale: 700 long references (over 32 KB) give 700 boxes' 700 "$many"
expect 'stale: and no note' '' "$(cat "$g/many/stale.note")"

echo "== save: the save window drops the own sentences about the save (ww3d/playbook#672) =="
new_world
fresh
{
  human 'Sicher jetzt.'
  call toolu_s1 Bash '{"command":"bash .claude/hooks/session-state.sh save --session s4"}'
  result toolu_s1 'exit 3'
  said 'Die Sicherung meldet drei Kaesten.'
  said 'Ich hake die Kaesten jetzt ab.'
  said 'Danach sichere ich erneut.'
  said 'Das Skript laeuft noch einmal.'
  said 'Ich trage die Arbeitsliste nach.'
  said 'Die Check-Zeile kommt gleich.'
  said 'Gesichert ist es dann bald.'
  said 'Ich verdichte danach.'
  said 'Der Save ist fast durch.'
  said 'Den Hand-back schreibe ich danach.'
  said 'Ich hake den letzten Kasten ab.'
  said 'Die Sicherung laeuft erneut.'
  said 'Abgehakt ist alles bis auf einen.'
  said 'Das Skript gibt gleich Exit 0.'
  said 'Nach der Sicherung baue ich #1490 fertig.'
  said 'Sobald gesichert, schicke ich dir die Auswertung.'
  peer ctrl-x 'Wie weit ist die Sicherung?'
} > "$g/s4.jsonl"
ss s4 save --carrier 'o/r#1' --transcript "$g/s4.jsonl" --session s4
check_contains 'window: a promise with a reference stays a box' 'Nach der Sicherung baue ich #1490 fertig.' "$(wl s4)"
check_contains 'window: a promise to someone stays a box' 'Sobald gesichert, schicke ich dir die Auswertung.' "$(wl s4)"
check_contains 'window: a message in the window stays a box' 'Wie weit ist die Sicherung?' "$(wl s4)"
meta="$(wl s4 | grep -c -E 'Kaesten|sichere ich|Skript|Arbeitsliste|Check-Zeile|Gesichert ist|verdichte|Save ist|Hand-back|Kasten ab|laeuft erneut|Abgehakt')"
expect 'window: the 14 sentences about the save give at most one box' yes "$([ "$meta" -le 1 ] && echo yes || echo "$meta")"
# The same sentences outside a window: the maintainer's input closes it.
fresh
{ call toolu_s2 Bash '{"command":"bash .claude/hooks/session-state.sh save --session s5"}'; human 'Gut.'
  said 'Ich hake die Kaesten heute Abend ab.'; } > "$g/s5.jsonl"
ss s5 save --carrier 'o/r#1' --transcript "$g/s5.jsonl" --session s5
check_contains 'window: an input of the maintainer ends it' 'Ich hake die Kaesten heute Abend ab.' "$(wl s5)"

finish
