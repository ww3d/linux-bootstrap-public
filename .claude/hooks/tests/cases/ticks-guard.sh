#!/usr/bin/env bash
# Hook suite section: ticks.sh, the guard and the registration of lists
# Run alone: bash .claude/hooks/tests/cases/ticks-guard.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../ticks-setup.sh
. "$here/ticks-setup.sh"

echo "== the guard: open boxes and hand ticks warn in one line, they never hold (ww3d/playbook#734) =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_F
v="$(new_list guard 10)"
out="$(guard_says)"
expect "an open list only warns" "null" "$(printf '%s' "$out" | jq -r .decision | tr -d '\r')"
if has_text "10 offene Punkte in" "$out" && has_text "${v##*/}" "$out" && ! has_text 'Kasten 1' "$out"; then
  ok "  one line with the count and the path, no box text" "line"
else
  bad "  one line with the count and the path, no box text" "$out" "line"
fi
if has_text 'schliessen mit bash .claude/hooks/ticks.sh close' "$out"; then ok "  it names the next command" "close"; else bad "  it names the next command" "$out" "close"; fi
sed -i 's/^- \[ \] K1 /- [x] K1 /' "$v"
out="$(guard_says)"
if has_text '10 offene Punkte' "$out"; then ok "a tick by hand counts as open" "open"; else bad "a tick by hand counts as open" "$out" "open"; fi
printf '%s\n' '- [x] K99 erfunden' >> "$v"
out="$(guard_says)"
if has_text '11 offene Punkte' "$out"; then ok "a box the side list does not know is open" "open"; else bad "a box the side list does not know is open" "$out" "open"; fi
# require-receipt.sh carries the warning on the first stop of a turn only, and never holds.
printf '%s\n' '{"type":"user","message":{"role":"user","content":"x"}}' > "$t/stop.jsonl"
for active in false true; do
  out="$(jq -nc --arg p "$t/stop.jsonl" --argjson a "$active" '{transcript_path: $p, stop_hook_active: $a, session_id: "ticks-t", hook_event_name: "Stop"}' \
    | CLAUDE_PROJECT_DIR="$t/proj" bash "$stop" 2>/dev/null)"
  said=no; has_text '11 offene Punkte' "$out" && said=yes
  dec="$(printf '%s' "$out" | jq -r '.decision // "none"' 2>/dev/null | tr -d '\r')"
  expect "require-receipt.sh never holds the turn end (stop_hook_active $active)" "none $([ "$active" = false ] && echo yes || echo no)" \
    "${dec:-none} $said"
done
# The next turn end with the same count says nothing; a count that rises or falls warns again.
stop_once() { jq -nc --arg p "$t/stop.jsonl" '{transcript_path: $p, stop_hook_active: false, session_id: "ticks-t", hook_event_name: "Stop"}' \
  | CLAUDE_PROJECT_DIR="$t/proj" bash "$stop" 2>/dev/null; }
out="$(stop_once)"
expect "the same count at the next turn end: no output" "" "$out"
printf '%s\n' '- [x] K98 erfunden' >> "$v"
out="$(stop_once)"
said=no; has_text '12 offene Punkte' "$out" && said=yes
expect "a count that rises warns again" "yes" "$said"
msg="$(printf '%s' "$out" | jq -r .systemMessage | tr -d '\r')"
expect "  in one line of at most 200 characters" "1 yes" "$(printf '%s\n' "$msg" | grep -c .) $([ "${#msg}" -le 200 ] && echo yes || echo no)"
sed -i '/K98 erfunden/d' "$v"
out="$(stop_once)"
said=no; has_text '11 offene Punkte' "$out" && said=yes
expect "a count that falls warns again" "yes" "$said"
rm -rf "$t/proj/.agent"
out="$(jq -nc --arg p "$t/stop.jsonl" '{transcript_path: $p, stop_hook_active: false, session_id: "ticks-t", hook_event_name: "Stop"}' \
  | CLAUDE_PROJECT_DIR="$t/proj" bash "$stop" 2>/dev/null)"
if has_text 'offene Punkte' "$out"; then
  bad "without a registered list require-receipt.sh says nothing of ticks" "$out" "silent"
else
  ok "without a registered list require-receipt.sh says nothing of ticks" "silent"
fi

echo "== registration: any path, any folder, a lost side list =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_R
rm -rf "$t/proj/.agent"; mkdir -p "$t/proj/.agent/state" "$t/sub"
jq -n '{title: "x", boxes: [{key: "a", title: "A", carriers: ["o/r#1"], changes: []}]}' > "$t/dot.spec.json"
(cd "$t/proj" && bash "$ticks" open .agent/state/x.md "$t/dot.spec.json" >/dev/null)
out="$(cd "$t/sub" && guard_says)"
if has_text '1 offene Punkte in' "$out" && has_text '/x.md' "$out"; then ok "a list under a dot folder, opened by a relative path, warns from another folder" "warned"
else bad "a list under a dot folder, opened by a relative path, warns from another folder" "$out" "warned"; fi
mkdir -p "$t/proj/.agent/state/ticks/open/0dir"
out="$(jq -nc --arg p "$t/stop.jsonl" '{transcript_path: $p, stop_hook_active: false, session_id: "ticks-t", hook_event_name: "Stop"}' \
  | CLAUDE_PROJECT_DIR="$t/proj" bash "$stop" 2>/dev/null)"
if has_text 'offene Punkte' "$out"; then ok "a folder in the registry does not hide the lists beside it" "warned"; else bad "a folder in the registry does not hide the lists beside it" "$out" "warned"; fi
rm -rf "$t/proj/.agent/state/ticks/open/0dir" "$t/proj/.agent/state/x.json"
out="$(guard_says)"
if has_text '1 offene Punkte in' "$out"; then ok "a registered list without its side list still warns" "warned"; else bad "a registered list without its side list still warns" "$out" "warned"; fi

echo "== after a compaction the unread restore and its open box warn together, nothing holds =="
printf '%s\n' '{"type":"user","message":{"role":"user","content":"x"}}' \
  '{"type":"assistant","message":{"content":[{"type":"text","text":"x"}]}}' > "$t/stop2.jsonl"
rv="$t/proj/.agent/state/ticks-t-restore.md"
printf '# Restore\n\n## History without a carrier\n\n- [ ] L1 2026-11-20T1000Z promise: Ich baue den Zaehler neu.\n' > "$t/restore.in"
restore_list "$t/restore.in" "$rv"
printf 'need=compact.restore %s\n' "$rv" > "$cs_gate/ticks-t-compact-lock"
stop_out() { jq -nc --arg p "$t/stop2.jsonl" --argjson a false '{transcript_path: $p, stop_hook_active: $a, session_id: "ticks-t", hook_event_name: "Stop"}' \
  | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$t/proj" bash "$stop" 2>/dev/null; }
out="$(stop_out)"
if [ "$(printf '%s' "$out" | jq -r '.decision // "none"' 2>/dev/null | tr -d '\r')" = none ] && has_text 'Nach der Verdichtung ungelesen' "$out" \
   && has_text '1 offene Punkte in' "$out"; then
  ok "restore unread: one message with both warnings, no block" "warned"; else bad "restore unread: one message with both warnings, no block" "$out" "warned"; fi
rm -f "$cs_gate/ticks-t-compact-lock"
rm -f "$cs_gate/ticks-t-ticks-warned" # same count as the last warning; a fresh memory shows the list still counts it
out="$(stop_out)"
if has_text '1 offene Punkte in' "$out" && ! has_text 'Nach der Verdichtung ungelesen' "$out"; then
  ok "restore read: its open box still warns through the list" "list"; else bad "restore read: its open box still warns through the list" "$out" "list"; fi

# --- the minimum file of a switch warns each turn until the full restore comes (ww3d/playbook#750) ---
dn="$t/proj/.agent/state/ticks-t-succession.done"; mkdir -p "${dn%/*}"
printf 'predecessor=p\nat=2026-12-01T00:00:00Z\nminimum=yes\n' > "$dn"
out="$(stop_once)"; out2="$(stop_once)"
if has_text 'Mindestdatei' "$out" && has_text 'ticks-t-restore.md' "$out" && has_text 'session-state.sh restore --succession' "$out"; then
  ok "a .done with minimum=yes: one line with where, what is missing and the command" "warned"
else bad "a .done with minimum=yes: one line with where, what is missing and the command" "$out" "warned"; fi
if has_text 'Mindestdatei' "$out2"; then ok "  the next turn warns again with the same counts" "again"; else bad "  the next turn warns again with the same counts" "$out2" "again"; fi
out3="$(jq -nc --arg p "$t/stop.jsonl" '{transcript_path: $p, stop_hook_active: true, session_id: "ticks-t", hook_event_name: "Stop"}' \
  | CLAUDE_PROJECT_DIR="$t/proj" bash "$stop" 2>/dev/null)"
if ! has_text 'Mindestdatei' "$out3"; then ok "  the second stop of a turn says nothing" "once"; else bad "  the second stop of a turn says nothing" "$out3" "once"; fi
printf 'predecessor=p\nat=2026-12-01T00:10:00Z\n' > "$dn"
out="$(stop_once)"
if ! has_text 'Mindestdatei' "$out"; then ok "  a full restore rewrites the .done: no warning" "silent"; else bad "  a full restore rewrites the .done: no warning" "$out" "silent"; fi

echo "== a list with a holder {env, value} warns the holder's session alone (ww3d/playbook#688, PR 3) =="
rm -rf "$t/proj/.agent"
jq -n '{title: "Halter", holder: {env: "TICKS_T_HOLDER", value: "rcs_a"},
  boxes: [{key: "h1", title: "Kasten des Halters", carriers: [], changes: [{kind: "x", serverId: "h1", at: "2026-11-20T00:00:00Z"}]}]}' > "$t/holder.spec.json"
bash "$ticks" open "$t/holder.md" "$t/holder.spec.json" > /dev/null
out="$(TICKS_T_HOLDER=rcs_a guard_says)"
if has_text '1 offene Punkte in' "$out"; then ok "the holder is warned" "warned"; else bad "the holder is warned" "$out" "warned"; fi
expect "another session is not warned" "" "$(TICKS_T_HOLDER=rcs_b guard_says)"
expect "  its registration stays" 1 "$(find "$t/proj/.agent/state/ticks/open" -type f 2>/dev/null | wc -l | tr -d ' ')"
out="$(guard_says)"
if has_text '1 offene Punkte in' "$out"; then ok "a session without the variable is warned" "warned"; else bad "a session without the variable is warned" "$out" "warned"; fi
expect "  the side list keeps the holder" "TICKS_T_HOLDER rcs_a" "$(jq -r '"\(.holder.env) \(.holder.value)"' < "$t/holder.json" | tr -d '\r')"
jq 'del(.holder)' "$t/holder.spec.json" > "$t/holder2.spec.json"; bash "$ticks" open "$t/holder2.md" "$t/holder2.spec.json" > /dev/null
out="$(TICKS_T_HOLDER=rcs_b guard_says)"
if has_text 'holder2.md' "$out"; then ok "a list without a holder warns every session" "warned"; else bad "a list without a holder warns every session" "$out" "warned"; fi
expect "  its side list has no holder field" "null" "$(jq -r '.holder' < "$t/holder2.json" | tr -d '\r')"
rm -rf "$t/proj/.agent"

finish
