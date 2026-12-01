#!/usr/bin/env bash
# Hook suite section: the gates of the closed leak (ww3d/playbook#750) - the cursor of a save with open entries, the
# self-check that ends save with 4 and leaves the cursor, one count over the lists of a session (count, pending, guard).
# The other gates: leak-gates-size.sh, leak-gates-own.sh, leak-gates-takeover.sh.
# Run alone: bash .claude/hooks/tests/cases/leak-gates.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text and the stand-ins' commands as text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../leak-gates-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../leak-gates-setup.sh"
body ww3d_demo_50 'nichts'

echo "== save with open entries: exit 0, the cursor moves on (ww3d/playbook#750) =="
lg_proj cursor; t="$fix/lg-cursor.jsonl"; fresh
{ human 'Bau den Zaehler Wasserlinie bitte heute noch fertig.'; said 'Ich schaue es mir an.'
  human 'Und schreib die Doku zur Wasserlinie dazu.'; } > "$t"
lg_save "$p" lgc "$t" --carrier ww3d/demo#50
expect 'open entries: save ends with 0' 0 "$rc"
expect '  two open entries, counted by the tool' 2 "$(lg_ticks "$p" count --session lgc)"
expect '  the cursor stands on the last line read' '3 00000003-aaaa-4bbb-8ccc-dddddddddddd' "$(lg_state "$p" lgc '"\(.cursor.line) \(.cursor.uuid)"')"
check_contains '  the check line is written' 'checked: ' "$(lg_state "$p" lgc '.checkLine')"
expect '  checkedAt is an ISO time to the second' 1 \
  "$([[ $(lg_state "$p" lgc '.checkedAt') =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$ ]] && echo 1 || echo 0)"
human 'Ein neuer Satz nach dem Cursor zur Wasserlinie.' >> "$t"
lg_save "$p" lgc "$t" --carrier ww3d/demo#50
check_contains 'next save: it reads after the cursor' 'cursor: after L3 (uuid 00000003-' "$out"
expect '  the cursor moves on' 4 "$(lg_state "$p" lgc '.cursor.line')"
expect '  each sentence once: the two before and the new one' 3 "$(lg_ticks "$p" count --session lgc)"
v="$p/.agent/state/ticks/lgc/cut-2.json"
expect '  no key twice in the newest list' 0 "$(jq '[.boxes[].key] | length - (unique | length)' "$v" 2>/dev/null | tr -d '\r' || echo x)"

echo "== self-check: a broken coverage ends save with 4 and leaves the cursor (ww3d/playbook#750) =="
# A jq that hands the self-check an empty ledger: every candidate the reading left open looks lost.
lgjq="$fix/lg-jq"; mkdir -p "$lgjq"; printf '{}\n' > "$lgjq/empty.json"
cat > "$lgjq/jq" <<EOF
#!/usr/bin/env bash
a=("\$@"); hit=""
for x in "\${a[@]}"; do case "\$x" in *'neither paired nor in a list'*) hit=1 ;; esac; done
if [ -n "\$hit" ]; then
  for i in "\${!a[@]}"; do [ "\${a[i]}" = --slurpfile ] && [ "\${a[i+1]:-}" = l ] && a[i+2]="$lgjq/empty.json"; done
fi
exec "$real_jq" "\${a[@]}"
EOF
chmod +x "$lgjq/jq"
lg_proj check; t="$fix/lg-check.jsonl"; fresh
{ human 'Der erste Satz Kormoran steht offen.'; said 'Gut.'; } > "$t"
lg_save "$p" lgk "$t" --carrier ww3d/demo#50
expect 'a sound save: exit 0, the cursor on L2' '0 2' "$rc $(lg_state "$p" lgk '.cursor.line')"
human 'Der zweite Satz Kormoran kommt nach dem Cursor.' >> "$t"
PATH="$lgjq:$PATH" lg_save "$p" lgk "$t" --carrier ww3d/demo#50
expect 'coverage broken: save ends with 4' 4 "$rc"
check_contains '  it says what broke' 'self-check: coverage: ' "$out"
expect '  the cursor stays where the last sound save left it' 2 "$(lg_state "$p" lgk '.cursor.line')"
check_contains "  the save's line in cuts.jsonl names the break" 'coverage: ' "$(lg_cuts "$p" lgk '.check | if type == "array" then .[] else . end' | tail -n 1)"
expect "  the sound save's line says ok" ok "$(lg_cuts "$p" lgk '.check' | head -n 1)"
lg_save "$p" lgk "$t" --carrier ww3d/demo#50
expect 'the same save without the break: exit 0, the cursor on L3' '0 3' "$rc $(lg_state "$p" lgk '.cursor.line')"
human 'Der dritte Satz Kormoran kommt nach der Sicherung.' >> "$t"; lg_compact "$p" lgk "$t"
lg_restore "$p" lgk "$t" "$lgjq:$PATH"
expect 'restore with the break: the self-check is its first open entry' self-check \
  "$(lg_sect 'Open entries' "$(lg_rfile "$p" lgk)" | grep -m 1 '^- K' | cut -d' ' -f4)"
lv="$(sed -n 's/^List of this cut: \(.*\) - close its boxes there.*$/\1/p' "$(lg_rfile "$p" lgk)" | tr -d '\r')"
check_contains "  the restore's list carries the break for its line in cuts.jsonl" 'coverage: ' \
  "$(jq -r '.check | if type == "array" then .[] else . end' "${lv%.md}.json" 2>/dev/null | tr -d '\r')"

echo "== one count over the lists of a session: count, pending and the guard (ww3d/playbook#750) =="
lg_proj count; t="$fix/lg-count.jsonl"; fresh
{ human 'Satz Alpenbirkenzeisig eins ohne Traeger.'; human 'Satz Alpenbirkenzeisig zwei ohne Traeger.'; } > "$t"
lg_save "$p" lgn "$t" --carrier ww3d/demo#50
human 'Satz Alpenbirkenzeisig drei ohne Traeger.' >> "$t"
lg_save "$p" lgn "$t" --carrier ww3d/demo#50
{ said 'Ich raeume die Klone Alpenbirkenzeisig morgen auf.'; human 'Satz Alpenbirkenzeisig vier ohne Traeger.'; } >> "$t"
lg_save "$p" lgn "$t" --carrier ww3d/demo#50
expect 'three saves, three lists' 'cut-1.json cut-2.json cut-3.json' "$(cd "$p/.agent/state/ticks/lgn" && echo cut-*.json)"
expect 'count: the four sentences of the maintainer, each once' 4 "$(lg_ticks "$p" count --session lgn)"
expect 'count --own: the own promise alone' 1 "$(lg_ticks "$p" count --own --session lgn)"
pend="$(lg_ticks "$p" pending --session lgn)"
expect 'pending: one line per entry count counts' 4 "$(grep -c . <<< "$pend")"
check_contains '  newest first' 'Satz Alpenbirkenzeisig vier' "$(head -n 1 <<< "$pend")"
check_contains '  the oldest last' 'Satz Alpenbirkenzeisig eins' "$(tail -n 1 <<< "$pend")"
expect '  --limit 2 --offset 3: what is left after three' 1 "$(lg_ticks "$p" pending --limit 2 --offset 3 --session lgn | grep -c .)"
expect '  --own: the own promise' 1 "$(lg_ticks "$p" pending --own --session lgn | grep -c 'Alpenbirkenzeisig morgen')"
g="$(cd "$p" && TICKS_PLAIN=1 CLAUDE_PROJECT_DIR="$p" TMPDIR="$cs_tmp" bash "$hooks/ticks.sh" guard < /dev/null 2>&1)"
expect 'guard: it warns about the same four entries' '4 offene Punkte in .agent/state/ticks/lgn/cut-3.md, schliessen mit bash .claude/hooks/ticks.sh close' "$g"


echo "== a session id shaped like a uuid: its old key and the new one are one entry (ww3d/playbook#750) =="
lg_proj ckey; t="$fix/lg-ckey.jsonl"; fresh; s=01a22baf-06f0-7ca7-b54e-f922292013aa
human 'Satz Bergfinkenschwarm eins ohne Traeger.' > "$t"
lg_save "$p" "$s" "$t" --carrier ww3d/demo#50
l="$p/.agent/state/ticks/$s/cut-1.json"
k="$(jq -r '.boxes[] | select(.kind == "human") | .key' "$l" | tr -d '\r')"
jq --arg k "$s:${k%%:*}" '.boxes += [{id: "K99", key: $k, title: "t", core: "Satz Bergfinkenschwarm eins ohne Traeger.",
  kind: "human"}]' "$l" > "$l.tmp" && mv -f "$l.tmp" "$l"
expect 'count: the old key <session>:<uuid> and <uuid>:human:0 count once' 1 "$(lg_ticks "$p" count --session "$s")"

echo "== the handover passes each failure on, and replaces a file a reader holds (ww3d/playbook#750) =="
lg_proj hand; t="$fix/lg-hand.jsonl"; fresh
{ human 'Bitte den Reiher-Bericht heute pruefen.'; said 'Gut.'; } > "$t"
lg_save "$p" lgh "$t" --carrier ww3d/demo#50; lg_compact "$p" lgh "$t"
lg_hint() { # PATH -> the restore's hint after a compaction
  printf 'instructed=1\n' > "$cs_gate/lgh-compact-rules"
  restore_event lgh "$t" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$p" PATH="$1" "$BASH" "$restore_cs" 2>&1
}
# The restore file of an earlier cut stands and a reader holds it open while the new one replaces it.
printf '# Restore of an earlier cut\n' > "$(lg_rfile "$p" lgh)"
exec 9< "$(lg_rfile "$p" lgh)"
o="$(lg_hint "$PATH")"
exec 9<&-
check_not_contains 'restore.md a reader holds open (Windows): the file of the earlier cut is replaced' 'Restore of an earlier cut' "$(cat "$(lg_rfile "$p" lgh)")"
expect 'restore.md a reader holds open is replaced (Windows): the hint names no failure' '' "$(grep -o 'Handover not checked[^.]*' <<< "$o")"
check_contains '  and carries the receipt' 'Handover ok: ' "$o"
expect '  the file handed over is the one the receipt measured' "$(sha256sum < "$(lg_rfile "$p" lgh)" | cut -d ' ' -f 1)" \
  "$(jq -r .handedSha256 "$(printf '%s\n' "$p"/.agent/state/ticks/lgh/cut-*.json | sort -V | tail -n 1)" | tr -d '\r')"
stub="$fix/lg-stub-sha"; mkdir -p "$stub"; printf '#!/usr/bin/env bash\nexit 1\n' > "$stub/sha256sum"; chmod +x "$stub/sha256sum"
lg_compact "$p" lgh "$t"
check_contains 'no SHA-256 of the file: the hint says the list failed and the plain file went over' \
  'Handover not checked: the list of this cut failed (exit 2), the plain file was handed over' "$(lg_hint "$stub:$PATH")"
stub="$fix/lg-stub-mv"; mkdir -p "$stub"
cat > "$stub/mv" <<STUB
#!/usr/bin/env bash
case "\$*" in *-restore.md.tmp*) [ -e "$stub/once" ] || { : > "$stub/once"; exit 1; } ;; esac
exec "$(command -v mv)" "\$@"
STUB
chmod +x "$stub/mv"
lg_compact "$p" lgh "$t"
check_contains 'restore.md cannot be replaced: the hint says the list failed and the plain file went over' \
  'Handover not checked: the list of this cut failed (exit 2), the plain file was handed over' "$(lg_hint "$stub:$PATH")"
stub="$fix/lg-stub-mv2"; mkdir -p "$stub"
cat > "$stub/mv" <<STUB
#!/usr/bin/env bash
case "\$*" in *-restore.md.tmp*) exit 1 ;; esac
exec "$(command -v mv)" "\$@"
STUB
chmod +x "$stub/mv"
lg_compact "$p" lgh "$t"
o="$(lg_hint "$stub:$PATH")"
check_contains 'neither the list nor the plain file in place: the hint says the restore was not written' \
  'Restore not written: ' "$o"
check_contains '  and names the whole stand to read instead' 'lgh-restore-all.md in full instead' "$o"

finish
