#!/usr/bin/env bash
# Hook suite section: the line of a cut beside its worked-off restore (ww3d/playbook#750) - written by the restore at
# once and completed later, a marker left over, a restore that did not finish - and the sending of lines: receipt and
# time limit.
# Run alone: bash .claude/hooks/tests/cases/cut-at-once.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

echo "== line of a cut at once, left over, aborted; sending (ww3d/playbook#750) =="
cut_proj_name=cut-once-proj
# shellcheck source=SCRIPTDIR/../cut-fixtures.sh
. "$(dirname "${BASH_SOURCE[0]}")/../cut-fixtures.sh"

# --- the restore writes the line at once, the turn end completes it (ww3d/playbook#750, question 2066) ---
tx="$fix/cut17.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut17 "$tx"
l="$(cutline cut17)"
expect 'at once: a session ending before its first turn end leaves the line, not free' '1 compact ran false' \
  "$(grep -c . <<< "$l") $(field "$l" '"\(.cut) \(.hook) \(free)"')"
expect 'at once: without its boundary the line carries the balance of the list' 'true true true' \
  "$(field "$l" '"\(.check != null) \(.restoreBytes != null) \(.oldestOpenAt != null)"')"
# What the receiver can match a line without a boundary by: session, cut id, the hook's time, the transcript.
id="$(sed -n 's/^cutId=//p' "$cs_gate/cut17-cut-pending")"
# The file name alone: Git Bash hands a native jq the path in its Windows form.
expect 'at once: the line names session, cut id, time of the cut and transcript' "cut17 $id true cut17.jsonl null" \
  "$(field "$l" '"\(.session) \(.cutId) \(.cutAt | test("^20[0-9-]+T[0-9:]+Z$")) \(.transcript | split("/") | last) \(.boundaryUuid)"')"
present_file 'at once: the marker stays for the turn end' "$cs_gate/cut17-cut-pending"
{ cut auto 13 13; ans g1 1 1 1 1; } >> "$tx"
read_all cut17; tick cut17; stop cut17 "$tx" > /dev/null
l="$(cutline cut17)"
expect 'completed: the same line, free, with the boundary' "1 $id true 13" "$(grep -c . <<< "$l") $(field "$l" '"\(.cutId) \(free) \(.preTokens)"')"
# A report that comes again after the line is free writes nothing over it.
printf 'cut=compact\ncutId=%s\nfrom=0\ntranscript=%s\nstopHolds=0\n' "$id" "$tx" > "$cs_gate/cut17-cut-pending"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut17 bash "$ss" report --undone --transcript "$tx" > /dev/null 2>&1)
expect 'completed: a later report keeps the free line' '1 true' "$(cutline cut17 | grep -c .) $(field "$(cutline cut17)" 'free')"
# The boundary stands in the transcript already when the restore runs: still one line.
tx="$fix/cut18.jsonl"; fresh
{ human 'los'; TX_TS=2099-11-12T10:05:00.000Z cut auto 14 14; ans h1 1 1 1 1; } > "$tx"
restore cut18 "$tx"
expect 'boundary first: the line of the restore holds it' '1 false 14' \
  "$(cutline cut18 | grep -c .) $(field "$(cutline cut18)" '"\(free) \(.preTokens)"')"
read_all cut18; tick cut18; stop cut18 "$tx" > /dev/null
l="$(cutline cut18)"
expect 'boundary first: completed in place' '1 true 14' "$(grep -c . <<< "$l") $(field "$l" '"\(free) \(.preTokens)"')"

# --- a new compaction finds the old marker: its line with done false first ---
tx="$fix/cut8.jsonl"; fresh
{ human 'los'; } > "$tx"
restore cut8 "$tx"
{ cut auto 11 11; ans f1 1 1 1 1; said 'Weiter ohne Abhaken.'; } >> "$tx"
restore cut8 "$tx"
l="$(cutline cut8 | head -n 1)"
expect 'undone: the old marker is a line done false' 'false ran null' "$(field "$l" '"\(free) \(.hook) \(.freeAt)"')"
expect 'undone: its line got the boundary, the new cut has its own' '2 true false' \
  "$(cutline cut8 | jq -s -r '"\(length) \(.[0].boundaryUuid != null) \(.[1].boundaryUuid != null)"' | tr -d '\r')"
present_file 'undone: the new marker stands' "$cs_gate/cut8-cut-pending"
# save reports a standing marker as done false too
{ cut auto 12 12; ans f2 1 1 1 1; } >> "$tx"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cut8 bash "$ss" save --transcript "$tx" > /dev/null 2>&1)
expect 'undone by save: a second line done false' 2 "$(cutline cut8 | jq -s "$free_jq"'map(select(free == false)) | length' | tr -d '\r')"
absent_file 'undone by save: the marker is dropped' "$cs_gate/cut8-cut-pending"

# --- a restore hook that did not run to its end (ww3d/playbook#750): the turn end names it once, the marker stays ---
tx="$fix/cut-abort.jsonl"; fresh
{ human 'Bitte den Bau fertig machen.'; said 'Gut.'; ans m0 5 6 7 8; } > "$tx"
printf 'cut=compact\nat=2026-11-12T10:00:00Z\nfrom=3\ntranscript=%s\nrestore=pending\nstopHolds=0\n' "$tx" > "$cs_gate/cutab-cut-pending"
out="$(stop cutab "$tx")"
# shellcheck disable=SC2016 # the warning's own text, backquotes included
check_contains 'aborted restore: the turn end names the save' 'Restore abgebrochen: jetzt `bash .claude/hooks/session-state.sh save`' "$out"
present_file 'aborted restore: the marker stays for the save' "$cs_gate/cutab-cut-pending"
expect '  its line is written at the turn end, not done' '1 false true' \
  "$(cutline cutab | wc -l | tr -d ' ') $(field "$(cutline cutab)" '"\(free) \(.alarm | index("restore-incomplete") != null)"')"
check_not_contains 'aborted restore: named once' 'Restore abgebrochen' "$(stop cutab "$tx")"
(cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=cutab bash "$ss" save --transcript "$tx" >/dev/null 2>&1)
expect '  a later turn end and the save write no second line' 1 "$(cutline cutab | wc -l | tr -d ' ')"
absent_file '  and the save drops the marker' "$cs_gate/cutab-cut-pending"

# --- the receipt: sent only with exit 0 or 12 and exactly one line that is not empty ---
rcp="$fix/cut-receipt"; mkdir -p "$rcp"
# shellcheck disable=SC2016 # the text of the driver script, expanded when it runs
printf '. %q\ncut_send "$1"\n' "$hooks/lib/cut.sh" > "$rcp/run.sh"
receipt_case() { # name, channel script body -> sent and receipt of the one line
  printf '{"v":1,"session":"rcp","boundaryUuid":"r1","notChecked":[],"sent":false}\n' > "$rcp/cuts.jsonl"
  printf '#!/usr/bin/env bash\n%s\n' "$2" > "$rcp/$1.sh"
  PLAYBOOK_CARRIER_TEXT_CMD="bash $rcp/$1.sh" bash "$rcp/run.sh" "$rcp/cuts.jsonl" > /dev/null 2>&1
  jq -r '"\(.sent) \(.receipt // "-")"' "$rcp/cuts.jsonl" | tr -d '\r'
}
expect 'receipt: exit 0 and one line is sent' 'true rcp r1' "$(receipt_case ok0 'echo "rcp r1"')"
expect 'receipt: exit 12 (queued at the receiver) and one line is sent' 'true rcp r1' "$(receipt_case ok12 'echo "rcp r1"; exit 12')"
expect 'receipt: empty lines around the one line do not count' 'true rcp r1' "$(receipt_case blank 'printf "\n rcp r1\n\n" | sed "s/^ //"')"
expect 'receipt: exit 0 without a line stays unsent' 'false -' "$(receipt_case none 'exit 0')"
expect 'receipt: two lines stay unsent' 'false -' "$(receipt_case two 'echo a; echo b')"
expect 'receipt: another exit with a line stays unsent' 'false -' "$(receipt_case refused 'echo "rcp r1"; exit 3')"

expect 'receipt: a refused line keeps the reason and the count' 'exit 3: nein 1' \
  "$(receipt_case why 'echo nein >&2; exit 3' >/dev/null; jq -r '"\(.sendError) \(.sendTries)"' "$rcp/cuts.jsonl" | tr -d '\r')"

# --- a line the channel refuses holds up none; each line goes as a file, however long (ww3d/playbook#750) ---
hf="$fix/cut-byfile"; mkdir -p "$hf"
printf -v long '%045000d' 0
{ printf '{"v":1,"session":"bad","boundaryUuid":"x1","notChecked":[],"sent":false}\n'
  printf '{"v":1,"session":"long","boundaryUuid":"x2","notChecked":[],"pad":"%s","sent":false}\n' "$long"
  printf '{"v":1,"session":"after","boundaryUuid":"x3","notChecked":[],"sent":false}\n'; } > "$hf/cuts.jsonl"
# The stand-in notes verb, switch, session, length of the file and its path, and refuses the session "bad".
cat > "$hf/send.sh" <<'STUB'
#!/usr/bin/env bash
d="${0%/*}"
printf '%s %s %s %s %s\n' "$1" "$2" "$(jq -r .session "$3" | tr -d '\r')" "$(wc -c < "$3" | tr -d ' ')" "$3" >> "$d/got"
grep -c send "$3" >> "$d/fields"
if grep -q '"session":"bad"' "$3"; then echo "unknown session ghp_abcdefghijklmnopqrstuvwxyz" >&2; exit 1; fi
echo receipt
STUB
# shellcheck disable=SC2016 # the text of the driver script, expanded when it runs
printf '. %q\ncut_send "$1"\n' "$hooks/lib/cut.sh" > "$hf/run.sh"
by_file() { PLAYBOOK_CUT_CLOCK='echo 0' PLAYBOOK_CARRIER_TEXT_CMD="bash $hf/send.sh" bash "$hf/run.sh" "$hf/cuts.jsonl"; }
by_file
expect 'by file: every line goes as report --file' 'report --file bad|report --file long|report --file after' \
  "$(awk '{ print $1, $2, $3 }' "$hf/got" | paste -s -d '|')"
expect 'by file: the line of 45,000 characters comes whole and is sent' 'true true' \
  "$(awk '$3 == "long" { big = ($4 > 45000) } END { print (big ? "true" : "false") }' "$hf/got") $(sed -n 2p "$hf/cuts.jsonl" | jq -r .sent | tr -d '\r')"
expect 'refused: the later lines are sent, the refused one stays' 'false true true' \
  "$(jq -r .sent "$hf/cuts.jsonl" | tr -d '\r' | paste -s -d ' ')"
expect 'refused: the reason is masked' 'exit 1: unknown session ghp_[masked]' "$(jq -r '.sendError // empty' "$hf/cuts.jsonl" | tr -d '\r')"
expect 'by file: no temp file stays' 0 "$(awk '{ print $5 }' "$hf/got" | while IFS= read -r p; do [ ! -e "$p" ] || echo "$p"; [ ! -e "$p.err" ] || echo "$p.err"; done | grep -c .)"
# A line not tried yet goes before the refused one.
printf '{"v":1,"session":"new","boundaryUuid":"x4","notChecked":[],"sent":false}\n' >> "$hf/cuts.jsonl"
: > "$hf/got"; by_file
expect 'refused: it comes again, behind the line not tried yet' 'new bad' "$(awk '{ print $3 }' "$hf/got" | paste -s -d ' ')"
expect 'refused: tries are counted, every line stands once' '2 4' \
  "$(jq -r '.sendTries // empty' "$hf/cuts.jsonl" | tr -d '\r') $(grep -c . "$hf/cuts.jsonl")"
expect 'refused: what goes to the channel carries no send fields' 0 "$(grep -c -v '^0' "$hf/fields")"
# Taken at last: the reason and the count leave the line.
printf '#!/usr/bin/env bash\necho receipt\n' > "$hf/send.sh"; by_file
expect 'taken later: sent, without reason and count' 'true false false' \
  "$(head -n 1 "$hf/cuts.jsonl" | jq -r '"\(.sent) \(has("sendError")) \(has("sendTries"))"' | tr -d '\r')"
# A send the end of the report cuts short marks nothing.
printf '{"v":1,"session":"cutoff","boundaryUuid":"x5","notChecked":[],"sent":false}\n' > "$hf/cuts.jsonl"
printf '#!/usr/bin/env bash\nexit 124\n' > "$hf/send.sh"
PLAYBOOK_CUT_CLOCK='echo 70' PLAYBOOK_CARRIER_TEXT_CMD="bash $hf/send.sh" bash "$hf/run.sh" "$hf/cuts.jsonl"
expect 'cut short: no reason, no count' 'false false' "$(jq -r '"\(.sent) \(has("sendTries"))"' "$hf/cuts.jsonl" | tr -d '\r')"
# A TERM while sending: neither the file of the line nor its error file stays (REQ-1702).
# shellcheck disable=SC2016 # the text of the stand-in and the driver, expanded when they run
{ printf '#!/usr/bin/env bash\nkill -TERM "$(cat "${0%%/*}/pid")"\nsleep 1\n' > "$hf/send.sh"
  printf '. %q\nprintf "%%s" "$$" > %q\ncut_send "$1"\n' "$hooks/lib/cut.sh" "$hf/pid" > "$hf/run-term.sh"; }
mkdir -p "$hf/tmp"
TMPDIR="$hf/tmp" PLAYBOOK_CUT_CLOCK='echo 0' PLAYBOOK_CARRIER_TEXT_CMD="bash $hf/send.sh" bash "$hf/run-term.sh" "$hf/cuts.jsonl"; rc=$?
expect 'cut short by TERM: the report ends with 143 and no temp file stays' '143 0' "$rc $(find "$hf/tmp" -type f | grep -c .)"

# --- the channel: slow sends end at 8 s, each one taken is written at once, the rest waits ---
sl="$fix/cut-slowsend"; mkdir -p "$sl"
for k in 1 2 3 4 5; do printf '{"v":1,"session":"slow","boundaryUuid":"b%s","notChecked":[],"sent":false}\n' "$k"; done > "$sl/cuts.jsonl"
printf '5\n' > "$sl/clock"
# Each send takes 2.5 s on the stand-in clock and notes how many sends the file already holds.
# shellcheck disable=SC2016 # the text of the stand-in script, expanded when it runs
printf '#!/usr/bin/env bash\ngrep -c sent.:true %q >> %q\nprintf "%%s\\n" $(( $(cat %q) + 25 )) > %q\necho receipt\n' \
  "$sl/cuts.jsonl" "$sl/log" "$sl/clock" "$sl/clock" > "$sl/send.sh"
# shellcheck disable=SC2016 # the text of the driver script, expanded when it runs
printf '. %q\ncut_send "$1"\n' "$hooks/lib/cut.sh" > "$sl/run.sh"
slow_send() { PLAYBOOK_CUT_CLOCK="cat $sl/clock" PLAYBOOK_CARRIER_TEXT_CMD="bash $sl/send.sh" bash "$sl/run.sh" "$sl/cuts.jsonl"; }
slow_send; rc=$?
expect 'slow sends: the sending ends by itself at 8 s' 0 "$rc"
expect 'slow sends: three go before 8 s, two wait' '3 2' "$(grep -c '"sent":true' "$sl/cuts.jsonl") $(grep -c '"sent":false' "$sl/cuts.jsonl")"
expect 'slow sends: each send taken is in the file before the next starts' '0 1 2' "$(tr -d '\r' < "$sl/log" | paste -s -d ' ')"
printf '5\n' > "$sl/clock"; slow_send
expect 'slow sends: the next report sends the rest, nothing twice' '5 5' "$(grep -c '"sent":true' "$sl/cuts.jsonl") $(wc -l < "$sl/log" | tr -d ' ')"
# Another report appends its line while the first send runs: the line stays.
for k in 1 2; do printf '{"v":1,"session":"slow","boundaryUuid":"b%s","notChecked":[],"sent":false}\n' "$k"; done > "$sl/cuts.jsonl"
printf '5\n' > "$sl/clock"
# shellcheck disable=SC2016 # the text of the stand-in script, expanded when it runs
printf 'grep -q other %q || printf "%%s\\n" %q >> %q\necho receipt\n' "$sl/cuts.jsonl" '{"v":1,"session":"other","boundaryUuid":"o1","notChecked":[],"sent":false}' \
  "$sl/cuts.jsonl" > "$sl/send.sh"
slow_send
expect 'slow sends: a line appended meanwhile stays, the sent ones are marked' '1 2 3' \
  "$(grep -c '"session":"other"' "$sl/cuts.jsonl") $(grep -c '"sent":true' "$sl/cuts.jsonl") $(wc -l < "$sl/cuts.jsonl" | tr -d ' ')"

# --- a line without its boundary over a long history: the balance does not ride on the command line ---
# 900 sentences of the maintainer: their keys in the list's balance pass 40,000 characters, more than Windows takes
# for a native jq (32,767, ww3d/playbook#764); the line still comes, with its balance.
tx="$fix/cut19.jsonl"; fresh
for i in {1..900}; do human "satz $i"; done > "$tx"
restore cut19 "$tx"
l="$(cutline cut19)"
expect 'a long history: the line without its boundary comes, with its balance' '1 true true' \
  "$(grep -c . <<< "$l") $(field "$l" '"\(.check != null) \(.restoreBytes != null)"')"

# --- a line that cannot be written ends the report with 2, and the marker stays (ww3d/playbook#764) ---
# The callers drop the marker only on success (session-state.sh, successor.sh: cut_report ... && rm -f the marker).
# A temp file that cannot be made, or a jq ending without output, once let the line go missing with exit 0.
mk="$cs_gate/cut19-cut-pending"; st="$proj/.agent/state/cut19.json"
# override (bash code run after loading lib/cut.sh) -> exit of the report, then whether the marker stands
fail_report() {
  local rc; TMPDIR="$cs_tmp" bash -c '. "$1/lib/cut.sh"; eval "$2"; cut_report undone "$3" cut19 "$4" "$5" && rm -f "$6"' \
    _ "$hooks" "$1" "$tx" "$st" "$cuts" "$mk" > /dev/null 2>&1; rc=$?
  printf '%s %s' "$rc" "$([ -f "$mk" ] && echo kept || echo gone)"
}
present_file 'unwritable: the marker of the long history stands before' "$mk"
expect 'unwritable: no temp file for the balance -> exit 2, the marker stays' '2 kept' \
  "$(fail_report 'cut_jsonfile() { return 2; }')"
expect 'unwritable: a line that comes out empty -> exit 2, the marker stays' '2 kept' \
  "$(fail_report 'cut_unreadable() { :; }')"
expect 'unwritable: the file of lines refuses the line -> exit 2, the marker stays' '2 kept' \
  "$(fail_report 'cut_append() { return 1; }')"

finish
