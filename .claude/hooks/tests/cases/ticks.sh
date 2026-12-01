#!/usr/bin/env bash
# Hook suite section: ticks.sh, the tick tool and its guard (ww3d/playbook#688)
# Run alone: bash .claude/hooks/tests/cases/ticks.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../ticks-setup.sh
. "$here/ticks-setup.sh"

echo "== ticks.sh close: only evidence the server shows counts =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_A
v="$(new_list honest 6)"
out="$(close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v")"; rc=$?
expect "honest tick: own comment after the change at the carrier" "0 x" "$rc $(mark_of "$v" K1)"
if grep -qE '^- \[x\] K1 Kasten 1 -> comment o/r#1#issuecomment-101 von bot 2026-11-20T11:00:00Z: X geprueft, passt$' "$v"; then
  ok "the view shows the evidence text the tool wrote" "x"; else bad "the view shows the evidence text the tool wrote" "$(grep 'K1 ' "$v" | head -1)" "tool text"; fi
out="$(close K2 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v")"; rc=$?
expect "the same reference for a second box is refused" "1 ' '" "$rc '$(mark_of "$v" K2)'"
out="$(close K2 erledigt o/r#2 --list "$v")"; rc=$?
expect "a real but foreign issue is refused" "1" "$rc"
if has_text 'stands at no carrier' "$out"; then ok "  it says why" "no carrier"; else bad "  it says why" "$out" "no carrier"; fi
out="$(close K2 erledigt o/r#3 --list "$v")"; rc=$?
expect "a pull request that referenced the carrier after the change counts" "0 x" "$rc $(mark_of "$v" K2)"
out="$(close K3 erledigt o/r@0000000 --list "$v")"; rc=$?
expect "an invented commit is refused" "1" "$rc"
tool_call toolu_B
out="$(close K3 erledigt o/r@bad1234 --list "$v")"; rc=$?
expect "a commit referenced only before the change is refused, its git date unread" "1" "$rc"
if grep -q 'repos/o/r/commits/bad1234 ' "$GH_DOUBLE_WORLD.calls" && ! grep -q 'commit.committer\|commit.author.date' "$hooks/lib/resolve.sh"; then
  ok "  the git date is never asked for" "server events only"
else
  bad "  the git date is never asked for" "read" "unread"
fi
out="$(close K3 erledigt o/r@abc1234 --list "$v")"; rc=$?
expect "a commit referenced at the carrier after the change counts" "0 x" "$rc $(mark_of "$v" K3)"
out="$(close K4 erledigt q901 --list "$v")"; rc=$?
expect "a question of a foreign issue is refused" "1" "$rc"
out="$(close K4 erledigt q902 --list "$v")"; rc=$?
expect "a question older than the change is refused" "1" "$rc"
out="$(close K4 erledigt q900 --list "$v")"; rc=$?
expect "a question answered after the change at the carrier counts" "0 x" "$rc $(mark_of "$v" K4)"
tool_call toolu_C
out="$(close K5 gelesen K5.2 "nur eine Rueckfrage" --list "$v")"; rc=$?
expect "gelesen with ids that are not the box's changes is refused" "1" "$rc"
out="$(close K5 gelesen K5.1 "Die Rueckfrage   betrifft X, X ist erledigt" --list "$v")"; rc=$?
expect "gelesen with exactly the box's changes counts" "0 x" "$rc $(mark_of "$v" K5)"
out="$(close K6 gelesen K6.1 "Die Rueckfrage betrifft X, X ist erledigt" --list "$v")"; rc=$?
expect "the same gelesen sentence (whitespace aside) in a second box is refused" "1" "$rc"
out="$(close K6 ungeprueft "Traeger ist privat" --list "$v")"; rc=$?
expect "ungeprueft closes with its reason" "0 u" "$rc $(mark_of "$v" K6)"
if grep -qE '^- \[u\] K6 Kasten 6 -> ungeprueft: Traeger ist privat$' "$v"; then ok "  the view shows [u] with the reason" "u"; else bad "  the view shows [u] with the reason" "$(grep 'K6 ' "$v")" "[u]"; fi
expect "every box closed: the guard lets the turn end, ungeprueft included" "" "$(guard_says)"
if [ -z "$(ls -A "$t/proj/.agent/state/ticks/open" 2>/dev/null)" ]; then ok "  the list is no longer registered" "dropped"; else bad "  the list is no longer registered" "registered" "dropped"; fi

echo "== one server object, one box; the evidence text from the server =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_J
v="$(new_list ident 3)"
close K1 erledigt https://github.com/o/r/issues/1#issuecomment-101 --list "$v" >/dev/null
out="$(close K2 erledigt https://github.com/o/r/issues/2#issuecomment-101 --list "$v")"; rc=$?
expect "the same comment under another issue number closes no second box" "1 ' '" "$rc '$(mark_of "$v" K2)'"
out="$(close K3 erledigt https://github.com/o/r/pull/77#issuecomment-101 --list "$v")"; rc=$?
expect "nor under a pull request URL" "1 ' '" "$rc '$(mark_of "$v" K3)'"
tool_call toolu_K
close K2 erledigt o/r@abc1234 --list "$v" >/dev/null
out="$(close K3 erledigt o/r@abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa --list "$v")"; rc=$?
expect "the long sha of a commit that closed a box already closes no second" "1 ' '" "$rc '$(mark_of "$v" K3)'"
if grep -qE '^- \[x\] K2 .*abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa' "$v"; then ok "  the view names the commit by its full sha" "full"
else bad "  the view names the commit by its full sha" "$(grep 'K2 ' "$v")" "full"; fi
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_J2
v="$(new_list ident2 1)"
close K1 erledigt https://github.com/o/r/pull/9#issuecomment-101 --list "$v" >/dev/null
if grep -qE '^- \[x\] K1 Kasten 1 -> comment o/r#1#issuecomment-101 ' "$v"; then ok "the evidence text names the comment's issue as the server gives it" "o/r#1"
else bad "the evidence text names the comment's issue as the server gives it" "$(grep 'K1 ' "$v")" "o/r#1"; fi

echo "== a time with offset, an empty sentence, the pull request of a commit not reachable =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_P
jq '.q903 = {status: "offen", erstelltAm: "2026-11-20T10:30:00+01:00", issue: "o/r#1", nachrichten: []}' "$t/channel.json" > "$t/c.json" && mv "$t/c.json" "$t/channel.json"
v="$(new_list misc 3)"
out="$(close K1 erledigt q903 --list "$v")"; rc=$?
expect "a question created 10:30+01:00 is older than the change at 10:00Z" "1" "$rc"
out="$(close K1 gelesen K1.1 "" --list "$v")"; rc=$?
expect "gelesen without a sentence is a usage error" "2" "$rc"
out="$(close K1 ungeprueft "  " --list "$v")"; rc=$?
expect "ungeprueft without a reason is a usage error" "2" "$rc"
world_set '.commits["abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"].pulls = [5] | .issues["o/r#1"].timelineItems.nodes |= map(select(.id != "E2"))'
echo "issues/5" > "$GH_DOUBLE_WORLD.down-path"
out="$(close K2 erledigt o/r@abc1234 --list "$v")"; rc=$?
rm -f "$GH_DOUBLE_WORLD.down-path"
expect "the pull request of a commit not reachable: [u], not refused" "3 u" "$rc $(mark_of "$v" K2)"

finish
