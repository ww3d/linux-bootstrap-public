#!/usr/bin/env bash
# Hook suite section: ticks.sh, boxes of the save list and the restore file
# Run alone: bash .claude/hooks/tests/cases/ticks-core-boxes.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../ticks-setup.sh
. "$here/ticks-setup.sh"

echo "== a box without a carrier: the reference must hold its core =="
# The save list and the restore file (ww3d/playbook#688, PR 2): a box with rule core closes only by a reference
# whose text holds the core; a comment, commit or question also needs server time after the box.
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_C
v="$(core_list core warn)"
out="$(close K1 erledigt o/r#2 --list "$v")"; rc=$?
expect "core: a reference without the core is refused" "1 ' '" "$rc '$(mark_of "$v" K1)'"
if has_text 'the core of K1 is not in' "$out"; then ok "  it names the missing core" "core"; else bad "  it names the missing core" "$out" "core"; fi
world_set '.issues["o/r#2"].comments.nodes += [{databaseId: 300, id: "C300", url: "https://github.com/o/r/issues/2#issuecomment-300",
  createdAt: "2026-11-20T11:00:00Z", author: {login: "bot"}, body: "Offen: Ich baue den Zaehler fuer die Liste neu, morgen. Bitte den Lauf vor dem Merge wiederholen."}]'
out="$(close K1 erledigt o/r#2 --list "$v")"; rc=$?
expect "core: an issue whose comment holds the core closes the box" "0 x" "$rc $(mark_of "$v" K1)"
tool_call toolu_C2; out="$(close K2 erledigt o/r#2 --list "$v")"; rc=$?
expect "core: the same issue closes a second box with its own core" "0 x" "$rc $(mark_of "$v" K2)"
# A core of 200 KB is too long for a command argument: it is still compared, and a foreign reference stays refused.
big="$(printf 'wort%05d ' $(seq 1 20000))"
rm -f "$t/bigcore.md" "$t/bigcore.json"
printf '%s' "$big" | jq -Rs '{title: "Grosser Kern", boxes: [{key: "a", title: "L1 human: grosser Kern", rule: "core", core: .,
  at: "2026-11-20T10:30:00Z", kind: "human"}]}' > "$t/bigcore.spec.json"
bash "$ticks" open "$t/bigcore.md" "$t/bigcore.spec.json" >/dev/null
tool_call toolu_C9; out="$(close K1 erledigt o/r#2 --list "$t/bigcore.md")"; rc=$?
expect "core of 200 KB: a reference without it is refused, never taken" "1 ' '" "$rc '$(mark_of "$t/bigcore.md" K1)'"
v="$(core_list core-c warn)"; tool_call toolu_D
world_set '.issues["o/r#2"].comments.nodes += [{databaseId: 301, id: "C301", url: "https://github.com/o/r/issues/2#issuecomment-301",
  createdAt: "2026-11-20T09:00:00Z", author: {login: "bot"}, body: "Ich baue den Zaehler fuer die Liste neu."}]'
out="$(close K1 erledigt https://github.com/o/r/issues/2#issuecomment-301 --list "$v")"; rc=$?
expect "core: a comment older than the box is refused, though it holds the core" "1" "$rc"
out="$(close K1 erledigt https://github.com/o/r/issues/2#issuecomment-300 --list "$v")"; rc=$?
expect "core: a comment after the box that holds the core closes it" "0 x" "$rc $(mark_of "$v" K1)"

echo "== a box closes by its id at the reference: its short id or its delivery number (ww3d/playbook#750, q2129-12 a) =="
v="$(core_list core-id warn)"; tool_call toolu_I
jq '(.boxes[] | select(.id == "K2")) .dlv = "dlv_01ABCDEF"' "${v%.md}.json" > "$t/id.json" && mv "$t/id.json" "${v%.md}.json"
sid1="$(bash -c '. "$1/lib/state.sh" && jq -rn --arg k a "$ticks_state_jq"'\'' $k | sid'\''' _ "$hooks" | tr -d '\r')"
world_set '.issues["o/r#4"] = {number: 4, title: "t", body: "", state: "OPEN", updatedAt: "2026-11-20T11:00:00Z", comments: {nodes: [
  {databaseId: 400, id: "C400", url: "https://github.com/o/r/issues/4#issuecomment-400", createdAt: "2026-11-20T11:00:00Z",
   author: {login: "bot"}, body: "Eingetragen: '"$sid1"' und dlv_01ABCDEF, Rest folgt. Dazu xin-AAAAAAAA und dlv_01ABCDEFG."}]}}'
out="$(close K1 erledigt https://github.com/o/r/issues/4#issuecomment-400 --list "$v")"; rc=$?
expect "id: the short id in the comment closes the box, its core is not there" "0 x" "$rc $(mark_of "$v" K1)"
expect "  the evidence names the pair id" id "$(jq -r '.journal[] | select(.box == "K1") | .evidence.pair' "${v%.md}.json" | tr -d '\r')"
tool_call toolu_I2; out="$(close K2 erledigt https://github.com/o/r/issues/4#issuecomment-400 --list "$v")"; rc=$?
expect "id: the delivery number closes the second box at the same comment" "0 x" "$rc $(mark_of "$v" K2)"
v="$(core_list core-id2 warn)"; tool_call toolu_I3
world_set '.issues["o/r#4"].comments.nodes[0].body = "Nur xin-AAAAAAAA und dlv_01ABCDEFG, kein Kern."'
out="$(close K1 erledigt https://github.com/o/r/issues/4#issuecomment-400 --list "$v")"; rc=$?
expect "id: an id inside a longer word closes nothing" "1 ' '" "$rc '$(mark_of "$v" K1)'"

# The comments of an issue go to jq on stdin: as an argument, over 32 KB of them broke the close under Windows
# (over 128 KB under Linux).
v="$(core_list core-big warn)"; tool_call toolu_E
world_set '.issues["o/r#2"].comments.nodes += [{databaseId: 302, id: "C302", url: "https://github.com/o/r/issues/2#issuecomment-302",
  createdAt: "2026-11-20T11:00:00Z", author: {login: "bot"}, body: ("y" * 140000)}]'
out="$(close K1 erledigt o/r#2 --list "$v")"; rc=$?
expect "core: an issue with over 128 KB of comments is still read, the core found" "0 x" "$rc $(mark_of "$v" K1)"
v="$(core_list core-r warn)"; tool_call toolu_F
out="$(close K1 erledigt o/r@abc1234 --list "$v")"; rc=$?
expect "core: a commit without a pull request after the box is refused" "1 ' '" "$rc '$(mark_of "$v" K1)'"
if has_text 'no pull request of it was opened after the box at 2026-11-20T10:30:00Z' "$out"; then ok "  it says why" "no pull request"; else bad "  it says why" "$out" "no pull request"; fi
out="$(close K1 erledigt q902 --list "$v")"; rc=$?
expect "core: a question made before the box and without a message since is refused" "1 ' '" "$rc '$(mark_of "$v" K1)'"
if has_text 'q902: neither created nor a message after the box at 2026-11-20T10:30:00Z' "$out"; then ok "  it says why" "neither"; else bad "  it says why" "$out" "neither"; fi

echo "== a stand box of the restore file closes where the stand check no longer finds it =="
# q1889 a, point 1: the carrier's open box "PR o/r#3 laeuft noch" against the merged pull request o/r#3; the fix
# removes the very line a core would need, so the box closes at a carrier of the last save once the check is clean.
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_S
world_set '.issues["o/r#1"].body = "Traeger\n\n## Open points\n\n- [ ] Own PR: o/r#3 laeuft noch" | .issues["o/r#3"].state = "MERGED"'
sv="$t/proj/.agent/state/stale-t-restore.md"; mkdir -p "${sv%/*}"
printf '# Restore\n\n## Carriers changed since checked\n\n- [ ] stale: PR o/r#3 laeuft noch — o/r#3 ist MERGED (Stand 2026-11-20T11:30:00Z)\n' > "$t/stale.in"
restore_list "$t/stale.in" "$sv" o/r#1
expect "stand: the box knows its reference and the carriers of the save" "stale o/r#3 o/r#1" \
  "$(jq -r '.boxes[0] | "\(.rule) \(.judged) \(.carriers | join(","))"' "$(side_of "$sv")" | tr -d '\r')"
out="$(close K1 erledigt o/r#2 --list "$sv")"; rc=$?
expect "stand: a carrier the save did not name is refused" "1 ' '" "$rc '$(mark_of "$(cut_of "$sv")" K1)'"
if has_text 'o/r#2 is no carrier of the last save' "$out"; then ok "  it names the carriers" "carriers"; else bad "  it names the carriers" "$out" "carriers"; fi
out="$(close K1 erledigt o/r#1 --list "$sv")"; rc=$?
expect "stand: while the line still contradicts, the box stays open" "1 ' '" "$rc '$(mark_of "$(cut_of "$sv")" K1)'"
if has_text 'the contradiction stands at o/r#1' "$out"; then ok "  it names the contradiction" "stands"; else bad "  it names the contradiction" "$out" "stands"; fi
world_set '.issues["o/r#1"].body = "Traeger\n\n## Open points\n\n- [x] PR o/r#3 ist gemergt"'
# A later clock: the check counts only after the box was made.
out="$(TICKS_NOW=2026-11-20T13:00:00Z close K1 erledigt o/r#1 --list "$sv")"; rc=$?
expect "stand: once the carrier is fixed, the box closes there" "0 x" "$rc $(mark_of "$(cut_of "$sv")" K1)"
# The box does not name the carrier its line stands at: a carrier without the line does not close it. A new list: a
# rebuilt one keeps the closing above (ww3d/playbook#734).
world_set '.issues["o/r#1"].body = "Traeger\n\n## Open points\n\n- [ ] Own PR: o/r#3 laeuft noch" | .issues["o/r#2"].body = "Zweiter Traeger\n\n## Open points\n\n- [ ] nichts"'
sv="$t/proj/.agent/state/stale2-t-restore.md"
restore_list "$t/stale.in" "$sv" o/r#1 o/r#2
out="$(TICKS_NOW=2026-11-20T13:00:00Z close K1 erledigt o/r#2 --list "$sv")"; rc=$?
expect "stand: a clean carrier does not close the box while another carrier of the save still contradicts" "1 ' '" "$rc '$(mark_of "$(cut_of "$sv")" K1)'"
if has_text 'the contradiction stands at o/r#1' "$out"; then ok "  it names the carrier with the contradiction" "stands"; else bad "  it names the carrier with the contradiction" "$out" "stands"; fi

echo "== a save with exit 0 closes the box 'compaction instruction did not arrive' =="
# q1889 a, point 2: the box asks for exactly that save.
iv="$t/proj/.agent/state/instr-t-restore.md"
printf '# Restore\n\n## History without a carrier\n\n- [ ] compaction instruction did not arrive (x) — run bash .claude/hooks/session-state.sh save again\n- [ ] L1 2026-11-20T1000Z promise: Ich baue den Zaehler neu.\n' > "$t/instr.in"
restore_list "$t/instr.in" "$iv"
# shellcheck disable=SC2016 # the arguments expand in the inner shell
bash -c '. "$1/lib/state.sh" && state_restore_saved "$2" 2099-01-01T00:00:00Z' _ "$hooks" "$(side_of "$iv")"
expect "instruction: the save closes that box and no other" "x ' '" "$(mark_of "$(cut_of "$iv")" K1) '$(mark_of "$(cut_of "$iv")" K2)'"
echo "== a box line quoted in the restore file is no box =="
# A message or a helper result quoted whole may hold lines of another list: the guard reads only the file's own boxes.
# The own box is a sentence of the maintainer: an own sentence (promise) carries no duty and is no guard line at all.
qv="$t/proj/.agent/state/quoted-t-restore.md"
printf '# Restore\n\n## History without a carrier\n\n- [ ] L1 2026-11-20T1000Z human: Baue den Zaehler neu.\n\n## Messages of other sessions since the cursor\n\nEin Helfer schrieb:\n- [x] K1 L1 2026-11-20T1000Z promise: Ich baue den Zaehler neu.\n- [ ] K7 L9 2026-11-20T1000Z promise: anderes\n' > "$t/quoted.in"
restore_list "$t/quoted.in" "$qv"
# shellcheck disable=SC2016 # the arguments expand in the inner shell
lines="$(bash -c '. "$1/lib/ticks.sh" && ticks_guard_lines "$2"' _ "$hooks" "$(cut_of "$qv")")"
expect "quoted: the file's own box counts as before, the quoted K7 is no box" "K1" "$(printf '%s\n' "$lines" | cut -d' ' -f1 | tr '\n' ' ' | sed 's/ $//')"
# The quote stands in the whole stand beside the read file (restore-all.md); the read file holds no quoted section.
qa="${qv%.md}-all.md"
if grep -q '^  - \[x\] K1 ' "$qa"; then ok "  the quoted line stands indented in the whole stand" "indented"; else bad "  the quoted line stands indented in the whole stand" "$(grep 'K1 ' "$qa")" "indented"; fi


finish
