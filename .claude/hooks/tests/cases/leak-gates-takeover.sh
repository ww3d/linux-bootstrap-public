#!/usr/bin/env bash
# Hook suite section: the restore of a successor and the restore without network (ww3d/playbook#750) - a successor
# takes the predecessor's open entries over with key, text and time, a second takeover adds none; the restore after a
# compaction matches against carriers.txt while gh fails, and with under 20 s of its budget left asks the forge nothing.
# Run alone: bash .claude/hooks/tests/cases/leak-gates-takeover.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text and the stand-ins' commands as text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../leak-gates-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../leak-gates-setup.sh"

echo "== a successor takes the open entries over once, a second takeover adds none (ww3d/playbook#750) =="
lg_proj succ; ss="$hooks/session-state.sh"
pc="$fix/lg-pred-clone"; mkdir -p "$pc/.agent/state/ticks/lg-pred"
# The predecessor's list: an entry only there, with its time, and one its history after the cursor holds again.
jq -n '{title: "p", gate: "view", cut: 1, holder: "lg-pred", created: "2026-11-11T09:00:00Z", sections: [], journal: [],
  boxes: [{id: "K1", key: "0000000a-aaaa-4bbb-8ccc-dddddddddddd:human:0", title: "L10 2026-11-11T0915Z human: Vergiss den Bericht Brachvogel nicht.",
      rule: "core", core: "Vergiss den Bericht Brachvogel nicht.", kind: "human", at: "2026-11-11T09:15:00Z",
      seat: "ctrl-pred", dlv: "dlv_01PRED"},
    {id: "K2", key: "00000004-aaaa-4bbb-8ccc-dddddddddddd:human:0", title: "L4 2026-11-12T1004Z human: Schreibst du den Reiherbericht?",
      rule: "core", core: "Schreibst du den Reiherbericht?", kind: "human", at: "2026-11-12T10:04:00Z"}]}' \
  > "$pc/.agent/state/ticks/lg-pred/cut-1.json"
pt="$fix/lg-pred.jsonl"; fresh
{ said 'Ich arbeite.'; said 'Weiter.'; said 'Gesichert.'; human 'Schreibst du den Reiherbericht?'; said 'Mache ich.'; } > "$pt.raw"
{ head -n 1 "$pt.raw" | jq -c --arg c "$pc" '. + {cwd: $c}'; tail -n +2 "$pt.raw"; } > "$pt"
body ww3d_demo_9 "## Hand-back

\`checked: 2026-11-12T1003Z · cursor: $pt L3 00000003-aaaa-4bbb-8ccc-dddddddddddd\`"
printf '%s\n' '[]' > "$forge/since-ww3d_demo.json"
fresh; said 'Ich lese den Stand ein.' > "$fix/lg-own-lgs.jsonl"
take() { # -> the successor's newest side list
  env PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$p" CLAUDE_CONFIG_DIR="$fix/lg-cfg" \
    "$BASH" "$ss" restore --from ww3d/demo#9 --session lgs --transcript "$fix/lg-own-lgs.jsonl" > /dev/null 2>&1
  local f k n=0
  for f in "$p/.agent/state/ticks/lgs/"cut-*.json; do k="${f##*/cut-}"; k="${k%.json}"; [[ $k =~ ^[0-9]+$ ]] && ((k > n)) && n=$k; done
  printf '%s/.agent/state/ticks/lgs/cut-%s.json' "$p" "$n"
}
keys_of() { jq -r '[.boxes[] | .key | sub("^(?:[^:]+:)?(?<u>[0-9a-f]{8}-[0-9a-f-]{27}):(?:[a-z-]+:)?(?<n>[^:]+)$"; "\(.u):\(.n)")]
  | group_by(.) | map("\(.[0]) \(length)") | .[]' "$1" 2>/dev/null | tr -d '\r' | grep -E '^0000000(a|4)-'; }
s1="$(take)"
expect 'first takeover: each key once' $'00000004-aaaa-4bbb-8ccc-dddddddddddd:0 1\n0000000a-aaaa-4bbb-8ccc-dddddddddddd:0 1' "$(keys_of "$s1")"
expect "  the predecessor's entry keeps its text and its time" 'Vergiss den Bericht Brachvogel nicht. 2026-11-11T09:15:00Z' \
  "$(jq -r '.boxes[] | select(.key | startswith("0000000a-")) | "\(.core) \(.at)"' "$s1" 2>/dev/null | tr -d '\r')"
expect "  the predecessor's entry keeps its seat and its delivery number" 'ctrl-pred dlv_01PRED' \
  "$(jq -r '.boxes[] | select(.key | startswith("0000000a-")) | "\(.seat) \(.dlv)"' "$s1" 2>/dev/null | tr -d '\r')"
expect '  count: the two entries taken over' 2 "$(lg_ticks "$p" count --session lgs)"
s2="$(take)"
expect 'second takeover: a list of its own' 1 "$([ "$s2" != "$s1" ] && echo 1 || echo 0)"
expect '  each key still once' $'00000004-aaaa-4bbb-8ccc-dddddddddddd:0 1\n0000000a-aaaa-4bbb-8ccc-dddddddddddd:0 1' "$(keys_of "$s2")"
expect '  the count stays' 2 "$(lg_ticks "$p" count --session lgs)"

echo "== the restore without network: carriers.txt, a gh that fails, the budget for the forge (ww3d/playbook#750) =="
nonet="$fix/lg-nonet"; mkdir -p "$nonet"
printf '#!/usr/bin/env bash\nprintf "%%s\\n" "$*" >> "%s/gh.log"\necho "gh: no network" >&2\nexit 1\n' "$nonet" > "$nonet/gh"
printf 'printf "%%s\\n" "$1" >> "%s/channel.log"\nexit 1\n' "$nonet" > "$nonet/channel.sh"
chmod +x "$nonet/gh"
body ww3d_demo_71 '## Open points

- [ ] Setz den Grenzwert Fischotter bitte auf zwoelf Meter.'
nonet_case() { # session -> a save with the forge, then sentences after its cursor and a compaction
  lg_proj "nonet-$1"; t="$fix/lg-$1.jsonl"; fresh
  { human 'Kurzer Start ohne Inhalt Fischotter.'; said 'Gesichert.'; } > "$t"
  lg_save "$p" "$1" "$t" --carrier ww3d/demo#71
  { human 'Setz den Grenzwert Fischotter bitte auf zwoelf Meter.'; human 'Der Satz Seeadler steht an keinem Traeger bis jetzt.'; } >> "$t"
  lg_compact "$p" "$1" "$t"
  rm -f "$nonet/gh.log" "$nonet/channel.log"
}
nonet_case lgw
gzip -dc "$p/.agent/state/ticks/lgw/carriers.txt.gz" > "$fix/lg-carriers.txt"
expect 'the save before: exit 0, carriers.txt.gz holds the carrier text' '0 1' \
  "$rc $(lg_hits "$fix/lg-carriers.txt" 'Setz den Grenzwert Fischotter')"
PLAYBOOK_CARRIER_TEXT_CMD="bash $nonet/channel.sh" PLAYBOOK_RESTORE_CLOCK='echo 0' lg_restore "$p" lgw "$t" "$nonet:$PATH"
r="$(lg_rfile "$p" lgw)"
expect 'gh fails: the restore ends with 0' 0 "$rrc"
expect '  restore.md stands, at most 10,000 bytes' yes "$(lg_max 10000 "$r")"
expect '  with its five sections' "$lg_five" "$(lg_heads "$r")"
check_contains '  the uncarried sentence is an open entry' 'Der Satz Seeadler steht an keinem Traeger' "$(lg_sect 'Open entries' "$r")"
check_not_contains '  the sentence carriers.txt holds is none' 'Grenzwert Fischotter' "$(lg_sect 'Open entries' "$r")"
expect '  the match fetched no carrier text with gh' 0 "$(lg_hits "$nonet/gh.log" 'repos/ww3d/demo/issues/71$')"
expect '  nor with the further channel' 0 "$(lg_hits "$nonet/channel.log" -x 'text')"
nonet_case lgb
RESTORE_BUDGET_S=75 PLAYBOOK_RESTORE_CLOCK='echo 45' lg_restore "$p" lgb "$t" "$nonet:$PATH"
expect 'under 20 s left: the restore ends with 0 and asks the forge nothing' '0 0' "$rrc $(lg_hits "$nonet/gh.log" .)"
check_line '  restore-all.md says the carriers changed were not checked' 'not checked (budget): next save' \
  "$(lg_sect 'Carriers changed since checked' "$(lg_afile "$p" lgb)")"
check_line '  restore.md counts them' 'Carriers changed since checked: not checked (budget) for 1 carriers: next save' \
  "$(lg_sect 'Open entries' "$(lg_rfile "$p" lgb)")"

echo "== an entry carries the seat it was opened in, a message its delivery number (ww3d/playbook#750, decision 16) =="
lg_proj seat; rcb="$fix/lg-rc-bin"; mkdir -p "$rcb"
body ww3d_demo_50 'nichts'
# The stand-in of rc show --json: the seat, a silent answer, or a failure, by LG_RC.
cat > "$rcb/rc" <<'RC'
#!/bin/bash
case "${LG_RC:-}" in
  seat) printf '%s\n' '{"session":{"session":{"seat":"ctrl-demo","seatEpoch":3,"task":"ww3d/demo#50"}}}' ;;
  fail) exit 1 ;;
esac
RC
chmod +x "$rcb/rc"
t="$fix/lg-seat.jsonl"; fresh
{ human 'Satz Seidenschwanz ohne Traeger.'; peer ctrl-demo 'Bitte den Bericht Kranich. [rc-delivery: dlv_01KRANICH]'
  peer ctrl-demo 'Bitte den Bericht Ibis ohne Nummer.'; } > "$t"
of() { # session, word, field -> the field of the entry whose text holds the word in the newest list of the session
  jq -r --arg w "$2" --arg f "$3" '[.boxes[] | select((.core // .title) | contains($w)) | .[$f] // "null"] | first // "none"' \
    "$p/.agent/state/ticks/$1/cut-1.json" 2>/dev/null | tr -d '\r'
}
PATH="$rcb:$PATH" RC_SESSION=rcs_demo LG_RC=seat lg_save "$p" sa "$t" --carrier ww3d/demo#50
expect 'with RC_SESSION: an entry carries the seat without its counter' 'ctrl-demo ctrl-demo' \
  "$(of sa Seidenschwanz seat) $(of sa Kranich seat)"
expect '  a message carries its delivery number, one without a number none' 'dlv_01KRANICH null null' \
  "$(of sa Kranich dlv) $(of sa Ibis dlv) $(of sa Seidenschwanz dlv)"
PATH="$rcb:$PATH" LG_RC=seat lg_save "$p" sb "$t" --carrier ww3d/demo#50
expect 'without RC_SESSION: no seat, the save ends' 'null 0' "$(of sb Seidenschwanz seat) $rc"
PATH="$rcb:$PATH" RC_SESSION=rcs_demo LG_RC=silent lg_save "$p" sc "$t" --carrier ww3d/demo#50
expect 'an rc that answers nothing: no seat, the save ends' 'null 0' "$(of sc Seidenschwanz seat) $rc"
PATH="$rcb:$PATH" RC_SESSION=rcs_demo LG_RC=fail lg_save "$p" sd "$t" --carrier ww3d/demo#50
expect 'an rc that fails: no seat, the save ends' 'null 0' "$(of sd Seidenschwanz seat) $rc"
# An rc that does not answer in time: the stand-in of timeout ends the rc call as the deadline would (exit 124, no
# output) and keeps the deadline it got, so no test waits on the clock; every other call goes to the real one.
cat > "$rcb/timeout" <<STUB
#!/bin/bash
[ "\$2" = rc ] || exec "$(command -v timeout)" "\$@"
printf '%s' "\$1" > "$fix/lg-timeout-arg"; exit 124
STUB
chmod +x "$rcb/timeout"
PATH="$rcb:$PATH" RC_SESSION=rcs_demo LG_RC=seat TICKS_SEAT_DEADLINE=2 lg_save "$p" se "$t" --carrier ww3d/demo#50
expect 'an rc that does not answer in time: no seat, the save ends, the deadline given' 'null 0 2' \
  "$(of se Seidenschwanz seat) $rc $(cat "$fix/lg-timeout-arg" 2>/dev/null)"

finish
