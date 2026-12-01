#!/usr/bin/env bash
# Hook suite section: own sentences without a duty (ww3d/playbook#750) - with only own sentences open the turn end is
# silent and the restore file counts them in one line; an own sentence three cuts open expires at the next save, into
# expired.md, counted in the save's line of cuts.jsonl.
# Run alone: bash .claude/hooks/tests/cases/leak-gates-own.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../leak-gates-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../leak-gates-setup.sh"
body ww3d_demo_50 'nichts'

echo "== only own sentences open: the turn end is silent, the restore file counts them (ww3d/playbook#750) =="
lg_proj own; t="$fix/lg-own.jsonl"; fresh
{ said 'Ich raeume die Klone Seeschwalbe morgen auf.'; said 'Erledigt, der Lauf Seeschwalbe ist gruen.'
  said 'Wir nehmen die zweite Variante Seeschwalbe.'; } > "$t"
lg_save "$p" lgo "$t" --carrier ww3d/demo#50
expect 'own sentences only: save ends with 0' 0 "$rc"
expect '  count 0, count --own 3' '0 3' "$(lg_ticks "$p" count --session lgo) $(lg_ticks "$p" count --own --session lgo)"
guard_line() { (cd "$p" && TICKS_PLAIN=1 CLAUDE_PROJECT_DIR="$p" TMPDIR="$cs_tmp" bash "$hooks/ticks.sh" guard < /dev/null 2>&1); }
expect '  the guard at the turn end says nothing' '' "$(guard_line)"
lg_compact "$p" lgo "$t"
lg_restore "$p" lgo "$t"
oe="$(lg_sect 'Open entries' "$(lg_rfile "$p" lgo)")"
check_line '  the restore file counts them in one line' '3 own sentences open, without a duty: bash .claude/hooks/ticks.sh pending --own' "$oe"
expect '  and lists none of them' 0 "$(grep -c 'Seeschwalbe' <<< "$oe")"
human 'Ein Satz Seeschwalbe des Menschen ohne Traeger.' >> "$t"
lg_save "$p" lgo "$t" --carrier ww3d/demo#50
check_contains 'beside a sentence of the maintainer the guard warns, about that one' '1 offene Punkte in ' "$(guard_line)"

echo "== an own sentence three cuts open expires at the next save (ww3d/playbook#750) =="
lg_proj expire; t="$fix/lg-expire.jsonl"; fresh; xf="$p/.agent/state/ticks/lge/expired.md"
said 'Ich raeume die Klone Kiebitz morgen auf.' > "$t"
for _ in 1 2 3; do lg_save "$p" lge "$t" --carrier ww3d/demo#50; done
expect 'three saves: still open, nothing expired' '1 0' "$(lg_ticks "$p" count --own --session lge) $(lg_hits "$xf" .)"
expect "  each save's line: ownOpen 1, expired 0" '1 0|1 0|1 0|' "$(lg_cuts "$p" lge '"\(.ownOpen) \(.expired)"' | tr '\n' '|')"
# A save whose list cannot be written appends nothing to expired.md: the next save expires the sentence once.
mvb="$fix/lg-mv-bin"; mkdir -p "$mvb"
cat > "$mvb/mv" <<STUB
#!/usr/bin/env bash
src="\${@: -2:1}"; dst="\${@: -1}"
# Only the write of the list that closes the sentence as expired fails, the writes before it pass.
case "\$dst" in */lge/cut-*.json) grep -Eq '"expired": ?[1-9]' "\$src" \
  && { echo "mv: cannot move to '\$dst': Device or resource busy" >&2; exit 1; } ;; esac
exec "$(command -v mv)" "\$@"
STUB
chmod +x "$mvb/mv"
PATH="$mvb:$PATH" TICKS_REPLACE_RETRY=1:0 lg_save "$p" lge "$t" --carrier ww3d/demo#50
expect 'a fourth save whose list is not written: exit other than 0, expired.md empty' 'yes 0' \
  "$([ "$rc" -ne 0 ] && echo yes || echo no) $(lg_hits "$xf" .)"
lg_save "$p" lge "$t" --carrier ww3d/demo#50
expect 'the fourth save: exit 0, the sentence no longer open' '0 0' "$rc $(lg_ticks "$p" count --own --session lge)"
check_contains '  expired.md holds its key and UTC' '- 00000001-aaaa-4bbb-8ccc-dddddddddddd:promise:0 2026-11-12T10:01:00Z ' \
  "$(cat "$xf" 2>/dev/null)"
check_contains '  and its whole text' 'Ich raeume die Klone Kiebitz morgen auf.' "$(cat "$xf" 2>/dev/null)"
expect "  the save's line: expired 1, ownOpen 0" '0 1' "$(lg_cuts "$p" lge '"\(.ownOpen) \(.expired)"' | tail -n 1)"
lg_save "$p" lge "$t" --carrier ww3d/demo#50
expect 'a fifth save expires nothing again' '1 0' "$(lg_hits "$xf" .) $(lg_cuts "$p" lge '.expired' | tail -n 1)"
# expired.md that cannot take the line: the save says so and ends other than 0, never silent (ww3d/playbook#764).
lg_proj expire-x; tx2="$fix/lg-expire-x.jsonl"; fresh
said 'Ich raeume die Klone Kiebitz morgen auf.' > "$tx2"
for _ in 1 2 3; do lg_save "$p" lgx "$tx2" --carrier ww3d/demo#50; done
mkdir -p "$p/.agent/state/ticks/lgx/expired.md"
lg_save "$p" lgx "$tx2" --carrier ww3d/demo#50
expect 'expired.md not writable: exit other than 0' 'yes' "$([ "$rc" -ne 0 ] && echo yes || echo no)"
check_contains '  and the save names the file' "/.agent/state/ticks/lgx/expired.md" "$(grep '^cannot write ' <<< "$out")"
# The save's line that cannot reach cuts.jsonl ends cut_save with 2, never with the status of the send after it.
lsts=("$p/.agent/state/ticks/lgx/"cut-*.md); lst="${lsts[-1]}"
TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$p" bash -c '. "$1/lib/state.sh"; . "$1/lib/cut.sh"; cut_append() { return 1; }
  cut_send() { return 0; }; cut_save lgx "$2" "$3/.agent/state/cuts.jsonl" "$3"' _ "$hooks" "$lst" "$p" > /dev/null 2>&1
expect 'the save line refused by cuts.jsonl: cut_save ends with 2' 2 "$?"
p="$fix/lg-expire"
lg_compact "$p" lge "$t"
lg_restore "$p" lge "$t"
oe="$(lg_sect 'Open entries' "$(lg_rfile "$p" lge)")"
check_contains 'restore: the file names expired in all' 'Expired own sentences so far: 1 in ' "$oe"
check_contains '  and the path of expired.md' '/.agent/state/ticks/lge/expired.md' "$(grep '^Expired own sentences' <<< "$oe")"

echo "== a save that cannot read its own count of old open entries says so (ww3d/playbook#750) =="
stub="$fix/lg-own-jq"; mkdir -p "$stub"
cat > "$stub/jq" <<STUB
#!/usr/bin/env bash
for x in "\$@"; do case "\$x" in *'.openOld // 0'*) exit 5 ;; esac; done
exec "$real_jq" "\$@"
STUB
chmod +x "$stub/jq"
lg_proj oldcount; t="$fix/lg-oldcount.jsonl"; fresh
human 'Ein Satz Rohrdommel des Menschen ohne Traeger.' > "$t"
PATH="$stub:$PATH" lg_save "$p" lgq "$t" --carrier ww3d/demo#50
check_contains 'old open not readable: the save names it' 'old open: not counted, ' "$out"

finish
