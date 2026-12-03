#!/usr/bin/env bash
# Hook suite section: the report after each cut (ww3d/playbook#487, decisions 24-30 in
# docs/decisions/2026-11-12T2316Z-playbook-487-meldung-decisions.md) - the marker of restore-compact-state.sh, the
# line require-receipt.sh has session-state.sh report write, silent cuts, the further channel and the replay.
# Run alone: bash .claude/hooks/tests/cases/cut-report.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

echo "== report after each cut: marker, line, silent cuts, channel, replay (ww3d/playbook#487) =="
cut_proj_name=cut-proj
# shellcheck source=SCRIPTDIR/../cut-fixtures.sh
. "$(dirname "${BASH_SOURCE[0]}")/../cut-fixtures.sh"

# --- a compaction of the main thread, worked off: one line done true, the marker gone ---
tx="$fix/cut1.jsonl"; fresh
{ human 'Bitte den Bau fertig machen.'; said 'Ich mache den Bau heute fertig.'; said 'Ich schicke die Liste morgen an ctrl-x.'
  ans m0 5 6 7 8; } > "$tx"
cs_state "$proj" cut1 1 2026-11-12T1004Z 2026-11-12T10:04:30Z
printf 'instructed=1\n' > "$cs_gate/cut1-compact-rules" # the PreCompact hook ran to its end
restore cut1 "$tx"
mk="$cs_gate/cut1-cut-pending"
present_file 'marker: the restore leaves it' "$mk"
check_line 'marker: it names the compaction kind' 'cut=compact' "$(cat "$mk" 2>/dev/null)"
check_line 'marker: it names the need of the restore file' 'need=compact.restore' "$(cat "$mk" 2>/dev/null)"
{ cut auto 180000 9000; summary 'Zusammenfassung'; ans m1 10 100 1000 50; ans m2 20 200 2000 60; } >> "$tx"
o_held="$(stop cut1 "$tx")"
check_contains 'warned: the unread restore warns at the turn end' 'Nach der Verdichtung ungelesen' "$o_held"
check_not_contains 'warned: nothing holds the turn end' '"decision"' "$o_held"
check_line 'warned: the warning is counted in the marker' 'stopHolds=1' "$(cat "$mk" 2>/dev/null)"
expect 'warned: the restore wrote its line already, not free' '1 false' "$(cutline cut1 | grep -c .) $(field "$(cutline cut1)" 'free')"
read_all cut1; tick cut1
out="$(stop cut1 "$tx")"
expect 'done: the turn end passes as without a report' '' "$out"
absent_file 'done: the marker is dropped after the line' "$mk"
l="$(cutline cut1)"
expect 'done: exactly one line' 1 "$(grep -c . <<< "$l")"
expect 'done: v 2, freed true, hook ran, cut compact' '2 true ran compact' "$(field "$l" '"\(.v) \(.freed) \(.hook) \(.cut)"')"
expect 'done: the boundary of this compaction' '00000005-b001-4bbb-8ccc-dddddddddddd 2026-11-12T10:05:00.000Z' \
  "$(field "$l" '"\(.boundaryUuid) \(.boundaryAt)"')"
expect 'done: trigger and tokens of the boundary' 'auto 180000 9000' "$(field "$l" '"\(.trigger) \(.preTokens) \(.postTokens)"')"
expect 'done: saved, with the lines between cursor and boundary' 'true 4' "$(field "$l" '"\(.saved) \(.cursorGap)"')"
expect 'done: version, kind, place from the project' '9.8.7 unknown local' "$(field "$l" '"\(.playbookVersion) \(.kind) \(.place)"')"
expect 'done: owner/repo from the origin' acme/widget "$(field "$l" '.repo')"
expect 'done: the boxes, one carried, the unchecked one open' '1 1 0' "$(field "$l" '.boxes.history | "\(.open) \(.carried) \(.struck)"')"
expect 'done: the hold counted' 1 "$(field "$l" '.lock.stopHolds')"
expect 'done: each need with its seconds' 'chat compact.restore' "$(field "$l" '.lock.needs | keys | join(" ")')"
expect 'done: seconds to free and freeAt are set' 'true true' "$(field "$l" '"\(.secondsToFree > 0) \(.freeAt | test("^20[0-9-]+T[0-9:]+Z$"))"')"
expect 'done: tokens after the boundary only, by kind' '30 300 3000 110' \
  "$(field "$l" '.tokens | "\(.input) \(.cacheWrite) \(.cacheRead) \(.output)"')"
expect 'done: no alarm' '[]' "$(field "$l" '.alarm | tostring')"
expect 'done: without the channel it stays local' 'false ["channel"]' "$(field "$l" '"\(.sent) \(.notChecked | tostring)"')"
check_not_contains 'done: no sentence of the history in the line' 'Bau fertig' "$l"
out="$(stop cut1 "$tx")"
expect 'done: the next turn end writes nothing more' 1 "$(cutline cut1 | grep -c .)"

# --- the verdict is the same with and without a report ---
tx="$fix/cut1b.jsonl"; fresh
{ human 'a'; cut auto 1 1; ans n1 1 1 1 1; } > "$tx"
v_plain="$(stop cut1b "$tx")"
printf 'cut=compact\nfrom=0\ntranscript=%s\nstopHolds=0\n' "$tx" > "$cs_gate/cut1b-cut-pending"
expect 'verdict: unchanged by a report' "$v_plain" "$(stop cut1b "$tx")"

# --- a helper's compaction: no marker, no line ---
tx="$fix/cut2.jsonl"; fresh
{ human 'Pruef das mit einem Helfer.'; call toolu_h1 Agent '{"description":"Pruefung","prompt":"x"}'; } > "$tx"
restore cut2 "$tx"
absent_file 'helper: no marker' "$cs_gate/cut2-cut-pending"
expect 'helper: no line' '' "$(cutline cut2)"

# --- one answer in three entries of one message.id: its usage counts once ---
tx="$fix/cut3.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut3 "$tx"
{ cut manual 5000 700; ans a1 1 10 100 1; ans a1 1 10 100 2; ans a1 1 10 100 3; ans a2 2 20 200 4; ans a2 2 20 200 5; ans a2 2 20 200 6; } >> "$tx"
read_all cut3; tick cut3
stop cut3 "$tx" > /dev/null
l="$(cutline cut3)"
expect 'message.id: each answer once, the last entry of it' '3 30 300 9' "$(field "$l" '.tokens | "\(.input) \(.cacheWrite) \(.cacheRead) \(.output)"')"
expect 'no save before the boundary: not-saved' 'false ["not-saved"]' "$(field "$l" '"\(.saved) \(.alarm | tostring)"')"
# The handover receipt of the restore stands in the line unchanged, whoever completes it (ww3d/playbook#750).
rf="$proj/.agent/state/cut3-restore.md"
expect 'receipt: bytes and SHA-256 of the restore file in the line' "$(wc -c < "$rf" | tr -d ' ') $(sha256sum < "$rf" | awk '{print $1}')" \
  "$(field "$l" '"\(.handedBytes) \(.handedSha256)"')"
expect 'receipt: captured of read in the line' 'true' "$(field "$l" '(.read | type) == "number" and .captured <= .read')"

# --- a boundary the hook never saw: the next save writes it, hook none ---
tx="$fix/cut4.jsonl"; fresh
{ human 'Erst arbeiten.'; cut auto 170000 8000; summary 'S'; ans b1 1 1 1 1; said 'Weiter.'; } > "$tx"
out="$(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut4 bash "$ss" save --transcript "$tx" 2>&1)"
l="$(cutline cut4)"
expect 'silent: one line from save' 1 "$(grep -c . <<< "$l")"
expect 'save: a line of its own, v 2, cut save, with its balance' '1 2 save true' \
  "$(saveline cut4 | jq -s -r '"\(length) \(.[0].v) \(.[0].cut) \(.[0] | has("openBefore") and has("keys"))"' | tr -d '\r')"
expect 'silent: hook none, done false, the numbers of the boundary' 'none false auto 170000 8000' \
  "$(field "$l" '"\(.hook) \(free) \(.trigger) \(.preTokens) \(.postTokens)"')"
expect 'silent: alarm silent-cut and not-saved' '["not-saved","silent-cut"]' "$(field "$l" '.alarm | tostring')"
expect 'silent: the state file keeps the last reported boundary' 2 "$(jq -r '.lastCutLine' "$proj/.agent/state/cut4.json" | tr -d '\r')"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut4 bash "$ss" report --transcript "$tx" > /dev/null 2>&1)
expect 'silent: a second run reports it no more' 1 "$(cutline cut4 | grep -c .)"
# A boundary in a helper's file never counts.
mkdir -p "${tx%.jsonl}/subagents"; { cut auto 1 1; } > "${tx%.jsonl}/subagents/agent-a1.jsonl"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut4 bash "$ss" report --transcript "$tx" > /dev/null 2>&1)
expect 'silent: a helper boundary is no cut' 1 "$(cutline cut4 | grep -c .)"
# A boundary marked isSidechain in the main file neither.
printf '%s\n' '{"uuid":"99999999-aaaa-4bbb-8ccc-dddddddddddd","timestamp":"2026-11-12T11:00:00.000Z","isSidechain":true,"type":"system","subtype":"compact_boundary","compactMetadata":{"trigger":"auto"}}' >> "$tx"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut4 bash "$ss" report --transcript "$tx" > /dev/null 2>&1)
expect 'silent: a side-thread boundary is no cut' 1 "$(cutline cut4 | grep -c .)"

# --- three denials in one turn: the valve ---
tx="$fix/cut5.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut5 "$tx"
{ cut auto 9 9; denied t1 1; denied t2 2; denied t3 3; ans c1 1 1 1 1; } >> "$tx"
read_all cut5; tick cut5
stop cut5 "$tx" > /dev/null
l="$(cutline cut5)"
expect 'valve: three denials counted, valve true' '3 true' "$(field "$l" '"\(.lock.denials) \(.lock.valve)"')"
check_contains 'valve: the alarm names it' 'valve' "$(field "$l" '.alarm | tostring')"

# --- the further channel: a failure keeps the line, the next report sends it again ---
chan="$fix/cut-chan"; mkdir -p "$chan"
printf '#!/usr/bin/env bash\nexit 1\n' > "$chan/fail.sh"
# shellcheck disable=SC2016  # $1 to $3 belong to the stub script, written literally
printf '#!/usr/bin/env bash\nprintf "%%s %%s %%s\\n" "$1" "$2" "$(cat "$3")" >> "%s/got.txt"\necho cut6-receipt\n' "$chan" > "$chan/ok.sh"
tx="$fix/cut6.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut6 "$tx"
{ cut auto 7 7; ans d1 1 1 1 1; } >> "$tx"
read_all cut6; tick cut6
stop_in "$tx" false cut6 | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" PLAYBOOK_CARRIER_TEXT_CMD="bash $chan/fail.sh" bash "$stop" > /dev/null 2>&1
l="$(cutline cut6)"
expect 'channel fails: the line stays local, sent false, channel checked' 'false []' "$(field "$l" '"\(.sent) \(.notChecked | tostring)"')"
absent_file 'channel fails: the marker is dropped all the same' "$cs_gate/cut6-cut-pending"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut6 PLAYBOOK_CARRIER_TEXT_CMD="bash $chan/ok.sh" \
  bash "$ss" report --transcript "$tx" > /dev/null 2>&1)
expect 'channel back: the line is sent true' true "$(field "$(cutline cut6)" '.sent')"
g="$(cat "$chan/got.txt" 2>/dev/null)"
check_contains 'channel back: the tool got report, the switch and the line in the file' 'report --file {"v":1' "$g"
check_not_contains 'channel back: the line sent carries no sent field' '"sent"' "$g"
expect 'channel back: every unsent line went, each once' "$(grep -c '"sent":true' "$cuts")" "$(grep -c '^report ' <<< "$g")"
expect 'channel back: the receipt stands in the line' cut6-receipt "$(field "$(cutline cut6)" '.receipt')"

# --- the report over its time limit: the verdict stands, the marker stays ---
tx="$fix/cut7.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut7 "$tx"
{ cut auto 3 3; ans e1 1 1 1 1; } >> "$tx"
read_all cut7; tick cut7
slow="$fix/cut-slow"; mkdir -p "$slow"
printf '#!/usr/bin/env bash\nexit 124\n' > "$slow/timeout"; chmod +x "$slow/timeout"
out="$(stop cut7 "$tx" "$slow:$PATH")"
expect 'time limit: the turn end passes as before' '' "$out"
present_file 'time limit: the marker stays for the next turn end' "$cs_gate/cut7-cut-pending"
expect 'time limit: only the line of the restore, not free' '1 false' "$(cutline cut7 | grep -c .) $(field "$(cutline cut7)" 'free')"
stop cut7 "$tx" > /dev/null
expect 'time limit: the next turn end writes it' 1 "$(cutline cut7 | grep -c .)"

# --- the transcript gone: a line that says so, no silent zero ---
printf 'cut=compact\nfrom=3\ntranscript=%s\nstopHolds=0\n' "$fix/no-such.jsonl" > "$cs_gate/cut9-cut-pending"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut9 bash "$ss" report > /dev/null 2>&1); rc=$?
expect 'unreadable: report ends with 0' 0 "$rc"
l="$(cutline cut9)"
expect 'unreadable: the alarm and what was not checked' '["transcript-unreadable"] ["channel","silent-cuts","transcript"]' \
  "$(field "$l" '"\(.alarm | tostring) \(.notChecked | tostring)"')"

# --- stopped by timeout mid-scan: the unmasked part of the transcript does not stay ---
tx="$fix/cut11.jsonl"; fresh
{ human 'los'; cut auto 100 10; ans t1 1 1 1 1; } > "$tx"
term="$fix/cut-term"; mkdir -p "$term"
# A jq that sends the report the TERM of `timeout` when the scan starts, and is the real one otherwise.
# shellcheck disable=SC2016 # the text of the stand-in script, expanded when it runs
printf '#!/usr/bin/env bash\ncase " $* " in *" live "*) kill -TERM "$(cat %q)"; exit 1 ;; esac\nexec %q "$@"\n' \
  "$term/pid" "$(command -v jq)" > "$term/jq"; chmod +x "$term/jq"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut11 PATH="$term:$PATH" \
  bash -c 'printf "%s" "$$" > "$1"; exec bash "$2" report --transcript "$3"' _ "$term/pid" "$ss" "$tx" > /dev/null 2>&1); rc=$?
expect 'timeout: the report ends on the TERM' 143 "$rc"
expect 'timeout: no part of the transcript stays' '' "$(ls "$cuts".part.* 2>/dev/null)"

# --- the marker's boundary: never one older than the marker, never one reported already ---
# from=0 (an empty transcript at the hook) and an earlier boundary in reach of the line slack.
tx="$fix/cut12.jsonl"; fresh
{ human 'los'; TX_TS=2026-11-12T09:00:00.000Z cut auto 100 10; ans d1 1 1 1 1; } > "$tx"
printf 'cut=compact\nat=2026-11-12T09:30:00Z\nfrom=0\ntranscript=%s\nstopHolds=0\n' "$tx" > "$cs_gate/cut12-cut-pending"
{ cut auto 200 20; ans d2 1 1 1 1; } >> "$tx"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut12 bash "$ss" report --transcript "$tx" > /dev/null 2>&1)
expect 'marker: an older boundary is not its own, it stays a silent cut' '200 none 100' \
  "$(cutline cut12 | jq -s -r "$free_jq"'"\(map(select(free))[0].preTokens) \(map(select(free | not))[0].hook) \(map(select(free | not))[0].preTokens)"' | tr -d '\r')"
# A marker without a time, the earlier boundary reported already.
tx="$fix/cut13.jsonl"; fresh
{ human 'los'; cut auto 100 10; ans e1 1 1 1 1; cut auto 200 20; ans e2 1 1 1 1; } > "$tx"
printf '{"lastCutUuid":"00000002-%s-4bbb-8ccc-dddddddddddd","lastCutLine":2}\n' "$cut_group" > "$proj/.agent/state/cut13.json"
printf 'cut=compact\nfrom=0\ntranscript=%s\nstopHolds=0\n' "$tx" > "$cs_gate/cut13-cut-pending"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut13 bash "$ss" report --transcript "$tx" > /dev/null 2>&1)
expect 'marker: a reported boundary is not its own' '1 200 true' \
  "$(cutline cut13 | jq -s -r "$free_jq"'"\(length) \(.[0].preTokens) \((.[0] | free))"' | tr -d '\r')"

# --- the replay: one line per boundary from the transcript alone, nothing written ---
tx="$fix/cut10.jsonl"; fresh
{ human 'los'
  call s1 Bash '{"command":"bash .claude/hooks/session-state.sh save --carrier ww3d/playbook#487"}'
  result s1 'checked: 2026-11-12T1002Z · cursor: /x/cut10.jsonl L1 00000001-aaaa-4bbb-8ccc-dddddddddddd'
  cut auto 100 10
  line '"type":"attachment","attachment":{"type":"hook_success","hookName":"SessionStart:compact","stdout":"{\"systemMessage\":\"Restore written: x (3 lines, 0 open boxes)\"}"}'
  line '"type":"attachment","attachment":{"type":"hook_success","hookName":"SessionStart:compact","content":"Playbook 26.1.0 | Core\n+ AGENTS.md"}'
  denied r1 1; denied r2 2; denied r3 3
  ans g1 1 1 1 1
  cut manual 200 20
  line '"type":"attachment","attachment":{"type":"file","content":"Restore written: quoted in a file, no hook"}'
  call q1 Bash '{"command":"grep -n locked require-rule-read.sh"}'
  result q1 '221: After the compaction this session is locked ... Valve: denial 3 of 3 in this turn'
  ans g2 1 1 1 1
  cut auto 300 30
  line '"type":"attachment","attachment":{"type":"hook_system_message","hookName":"SessionStart:compact","content":"Compact state restored: x (3 lines)"}'
  call r4 Bash '{"command":"ls"}'
  line '"type":"user","message":{"role":"user","content":[{"type":"tool_result","tool_use_id":"r4","is_error":true,"content":"PreToolUse:Bash hook error: After the compaction this session is locked until it has read in full"}]}'
} > "$tx"
before="$(cat "$cuts")"
rp="$(TMPDIR="$cs_tmp" bash "$ss" report --replay "$tx" "$fix/no-such.jsonl" 2>/dev/null)"; rc=$?
expect 'replay: exit 0 with one readable transcript' 0 "$rc"
expect 'replay: one line per boundary' 3 "$(grep -c . <<< "$rp")"
r1="$(sed -n 1p <<< "$rp")"; r2="$(sed -n 2p <<< "$rp")"; r3="$(sed -n 3p <<< "$rp")"
expect 'replay: the save before the first boundary, its cursor gap' 'true 3' "$(field "$r1" '"\(.saved) \(.cursorGap)"')"
expect 'replay: the restore hook ran at the first' 'ran' "$(field "$r1" '.hook')"
expect 'replay: version from the receipt, session from the file' '26.1.0 cut10' "$(field "$r1" '"\(.playbookVersion) \(.session)"')"
expect 'replay: the first has the valve' '["valve"]' "$(field "$r1" '.alarm | tostring')"
expect 'replay: restore not checked' '["restore"]' "$(field "$r1" '.notChecked | tostring')"
expect 'replay: the second without save and hook, a quoted restore line is no hook' '["not-saved","silent-cut"]' "$(field "$r2" '.alarm | tostring')"
expect 'replay: a quoted lock text is no denial' 0 "$(field "$r2" '.lock.denials')"
expect 'replay: a denial with the harness prefix counts' 1 "$(field "$r3" '.lock.denials')"
expect 'replay: the restore line of before ww3d/playbook#620 counts as the hook' 'ran' "$(field "$r3" '.hook')"
expect 'replay: nothing written' "$before" "$(cat "$cuts")"
TMPDIR="$cs_tmp" bash "$ss" report --replay "$fix/no-such.jsonl" > /dev/null 2>&1; rc=$?
expect 'replay: exit 2 without a readable transcript' 2 "$rc"
rp="$(TMPDIR="$cs_tmp" CLAUDE_CODE_REMOTE=true bash "$ss" report --replay "$tx" "$tx" 2>/dev/null)"
expect 'replay: a cloud session is web in every transcript' web "$(jq -s -r 'map(.place) | unique | join(",")' <<< "$rp" | tr -d '\r')"

# --- a boundary without a line whose restore hook ran: hook ran, no silent cut ---
tx="$fix/cut14.jsonl"; fresh
{ human 'los'; TX_TS=2026-11-12T09:00:00.000Z cut auto 100 10
  line '"type":"attachment","attachment":{"type":"hook_success","hookName":"SessionStart:compact","stdout":"{\"systemMessage\":\"Restore written: x\"}"}'
  ans h1 1 1 1 1; } > "$tx"
printf 'cut=compact\nat=2026-11-12T09:30:00Z\nfrom=0\ntranscript=%s\nstopHolds=0\n' "$tx" > "$cs_gate/cut14-cut-pending"
{ cut auto 200 20; ans h2 1 1 1 1; } >> "$tx"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut14 bash "$ss" report --transcript "$tx" > /dev/null 2>&1)
expect 'restore trace: the earlier boundary ran, no silent-cut' 'ran false' \
  "$(cutline cut14 | jq -s -r 'map(select(.preTokens == 100))[0] | "\(.hook) \(.alarm | index("silent-cut") != null)"' | tr -d '\r')"

# --- without jq: a bare line for the marker, the marker gone ---
use_csnojq
printf 'cut=compact\nfrom=0\nstopHolds=0\n' > "$cs_gate/cut15-cut-pending"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" PATH="$csnojq" "$BASH" "$ss" report --session cut15 > /dev/null 2>&1); rc=$?
expect 'no jq: report ends with 0' 0 "$rc"
expect 'no jq: one bare line, jq not checked' '1 ["jq"] true' "$(cutline cut15 | jq -s -r "$free_jq"'"\(length) \(.[0].notChecked | tostring) \((.[0] | free))"' | tr -d '\r')"
absent_file 'no jq: the marker is dropped' "$cs_gate/cut15-cut-pending"
# An undone cut keeps its marker for its caller; a line that cannot be written ends with 2 and keeps it
# (ww3d/playbook#764).
printf 'cut=compact\nfrom=0\nrestore=pending\nstopHolds=0\n' > "$cs_gate/cut15-cut-pending"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" PATH="$csnojq" "$BASH" "$ss" report --undone --session cut15 > /dev/null 2>&1); rc=$?
expect 'no jq, undone: report ends with 0' 0 "$rc"
present_file '  and keeps the marker' "$cs_gate/cut15-cut-pending"
mv "$proj/.agent/state/cuts.jsonl" "$proj/.agent/state/cuts.keep"; mkdir "$proj/.agent/state/cuts.jsonl"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" PATH="$csnojq" "$BASH" "$ss" report --session cut15 > /dev/null 2>&1); rc=$?
rmdir "$proj/.agent/state/cuts.jsonl"; mv "$proj/.agent/state/cuts.keep" "$proj/.agent/state/cuts.jsonl"
expect 'no jq, cuts.jsonl not writable: report ends with 2' 2 "$rc"
present_file '  and keeps the marker' "$cs_gate/cut15-cut-pending"
rm -f "$cs_gate/cut15-cut-pending"

# --- the channel: each send under 10 s, a failure holds up none ---
tl="$fix/cut-timeout"; mkdir -p "$tl"
# shellcheck disable=SC2016 # the text of the stand-in script, expanded when it runs
printf '#!/usr/bin/env bash\ns="$1"; [ "$1" != -k ] || s="$3"\n[ "$1" = -v ] || printf "%%s\\n" "$s" >> %q\nexec %q "$@"\n' "$tl/log" "$(command -v timeout)" > "$tl/timeout"; chmod +x "$tl/timeout"
grep -q -F '"sent":false' "$cuts" && [ "$(grep -c -F '"sent":false' "$cuts")" -ge 2 ]; expect 'channel: two unsent lines to begin with' 0 "$?"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut15 PATH="$tl:$PATH" PLAYBOOK_CARRIER_TEXT_CMD="bash $chan/fail.sh" \
  bash "$ss" report --transcript "$fix/cut1.jsonl" > /dev/null 2>&1)
expect 'channel: every unsent line is tried despite the failures, each under 10 s' "$(grep -c -F '"sent":false' "$cuts") ok" "$(awk '{ n++; if ($1 >= 10) bad = 1 } END { print n + 0, (bad ? "over" : "ok") }' "$tl/log" 2>/dev/null)"
# 137, the KILL of `timeout -k`, is noted as the time limit's 124.
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut15 PLAYBOOK_CARRIER_TEXT_CMD="exit 137 #" \
  bash "$ss" report --transcript "$fix/cut1.jsonl" > /dev/null 2>&1)
check_contains 'channel: a killed send is noted as exit 124' '"sendError":"exit 124' "$(cat "$cuts")"
# A TERM while sending: the rewritten copy of the lines does not stay.
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut15 PLAYBOOK_CARRIER_TEXT_CMD="kill -TERM \$(cat $term/pid)" \
  bash -c 'printf "%s" "$$" > "$1"; exec bash "$2" report --transcript "$3"' _ "$term/pid" "$ss" "$fix/cut1.jsonl" > /dev/null 2>&1); rc=$?
expect 'channel: the report ends on the TERM' 143 "$rc"
expect 'channel: no copy of the lines stays' '' "$(ls "$cuts".tmp.* 2>/dev/null)"

# --- the Stop hook: a warned hold counts too, the report gets at most 10 s ---
tx="$fix/cut16.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut16 "$tx"
{ cut auto 5 5; ans k1 1 1 1 1; } >> "$tx"
stop_in "$tx" true cut16 | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" bash "$stop" > /dev/null 2>&1
check_line 'warned hold: counted in the marker' 'stopHolds=1' "$(cat "$cs_gate/cut16-cut-pending" 2>/dev/null)"
read_all cut16; tick cut16; : > "$tl/log"
stop cut16 "$tx" "$tl:$PATH" > /dev/null
expect 'time limit: the report runs under 10 s at most' '10' "$(head -n 1 "$tl/log" 2>/dev/null)"

# --- the Stop hook: a count of open entries that fails holds the marker, it never frees the cut (ww3d/playbook#764) ---
# All boxes closed, then the list made unreadable: ticks.sh count ends with 2, which once read as "0 open".
tx="$fix/cut20.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut20 "$tx"
{ cut auto 5 5; ans k2 1 1 1 1; } >> "$tx"
read_all cut20; tick cut20
f="$(sed -n 's/^List of this cut: \(.*\) - close its boxes there.*/\1/p' "$proj/.agent/state/cut20-restore.md" | tr -d '\r')"
printf '{' >> "${f%.md}.json"
stop cut20 "$tx" > /dev/null
present_file 'count fails: the marker stays' "$cs_gate/cut20-cut-pending"
check_line 'count fails: the turn end holds it' 'stopHolds=1' "$(cat "$cs_gate/cut20-cut-pending" 2>/dev/null)"

# --- a marker that cannot be read: the report ends with 2 and writes no line, the marker stays (ww3d/playbook#764) ---
tx="$fix/cut21.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut21 "$tx"
{ cut auto 5 5; ans k2 1 1 1 1; } >> "$tx"
read_all cut21; tick cut21
if lock_read "$cs_gate/cut21-cut-pending"; then
  (cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" bash "$ss" report --session cut21 --transcript "$tx" > /dev/null 2>&1); rc=$?
  stop cut21 "$tx" > /dev/null
  unlock_read "$cs_gate/cut21-cut-pending"
  expect 'marker unreadable: report ends with 2' 2 "$rc"
  expect '  its line stays undone' false "$(cutline cut21 | jq -s -r "$free_jq"'map(free) | any' | tr -d '\r')"
  present_file '  the turn end keeps the marker' "$cs_gate/cut21-cut-pending"
else ok 'marker unreadable: skipped, this user reads every file' -; fi
# The balance of the cut's list that cannot be read fails the report too: never a line without its balance.
TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" bash -c '. "$1/lib/state.sh"; . "$1/lib/cut.sh"; cutlist_balance() { return 1; }
  cut_report done "$2" cut21 "$3/.agent/state/cut21.json" "$3/.agent/state/cuts.jsonl"' _ "$hooks" "$tx" "$proj" > /dev/null 2>&1
expect 'balance unreadable: report ends with 2' 2 "$?"
expect '  its line stays undone' false "$(cutline cut21 | jq -s -r "$free_jq"'map(free) | any' | tr -d '\r')"

# --- the boxes: the proof is what follows the last arrow ---
bx="$fix/cut-boxes.md"
printf '## History without a carrier\n- [x] A -> https://x.example -> erledigt\n- [x] B -> ww3d/playbook#1\n' > "$bx"
expect 'boxes: an arrow and a link in the box text are no proof' '1 1' \
  "$( (. "$hooks/lib/cut.sh"; cut_boxes "$bx") | jq -r '.history | "\(.carried) \(.struck)"' | tr -d '\r')"
printf '## History without a carrier\n- [u] K1 C\n  - ungeprueft: kein Beleg\n- [ ] K2 D\n' > "$bx"
# The arguments expand in the inner shell; the subshells above source cut.sh, which leaves hooks as set at the top.
# shellcheck disable=SC2016,SC2031
expect 'boxes: a box closed unchecked counts as open (q1892)' '2 0 0' \
  "$(bash -c '. "$1/lib/cut.sh" && cut_boxes "$2"' _ "$hooks" "$bx" | jq -r '.history | "\(.open) \(.carried) \(.struck)"' | tr -d '\r')"

finish
