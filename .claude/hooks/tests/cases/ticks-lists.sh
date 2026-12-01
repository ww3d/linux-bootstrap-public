#!/usr/bin/env bash
# Hook suite section: ticks.sh, big lists, warnings of the save list and legacy-check
# Run alone: bash .claude/hooks/tests/cases/ticks-lists.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../ticks-setup.sh
. "$here/ticks-setup.sh"

new_world; : > "$TICKS_TRANSCRIPT"

echo "== a list of many boxes is rebuilt with its closings, beyond the Windows command line =="
# The old list goes to jq as a file: as an argument, 120 long boxes (about 60 KB) broke save under Windows.
bv="$t/proj/.agent/state/big-t-save.md"; mkdir -p "${bv%/*}"
jq -n '{title: "Big", intro: "", boxes: [range(1; 121) | {key: "box \(.) \("x" * 400)", title: "box \(.) \("x" * 400)"}]}' > "$t/big.spec"
# shellcheck disable=SC2016 # the arguments expand in the inner shell
bash -c '. "$1/lib/ticks.sh" && ticks_open "$2" "$3" && ticks_journal "$(ticks_side "$2")" "{\"box\": \"K7\", \"how\": \"unchecked\", \"reason\": \"r\", \"by\": \"tool\", \"at\": \"2026-11-20T12:00:00Z\"}"' _ "$hooks" "$bv" "$t/big.spec"
cp "${bv%.md}.json" "$t/big-old.json"
# shellcheck disable=SC2016 # the arguments expand in the inner shell
bash -c '. "$1/lib/ticks.sh" && ticks_open "$2" "$3" "$4"' _ "$hooks" "$bv" "$t/big.spec" "$t/big-old.json"; rc=$?
expect "big list: the old list is over 32 KB" "yes" "$([ "$(wc -c < "$t/big-old.json")" -gt 32768 ] && echo yes || echo no)"
expect "big list: rebuilt with exit 0, the closing of K7 kept" "0 K7" "$rc $(jq -r '[.journal[].box] | join(",")' "${bv%.md}.json" | tr -d '\r')"
expect "big list: the rebuild keeps the creation time, a box without a time keeps its closing" "$(jq -r .created "$t/big-old.json" | tr -d '\r')" "$(jq -r .created "${bv%.md}.json" | tr -d '\r')"

# The guard hands its boxes to jq on stdin: as an argument, 120 long titles silenced it under Windows.
rm -rf "$t/proj/.agent"; mkdir -p "${bv%/*}"; jq '. + {gate: "warn"}' "$t/big.spec" > "$t/big-gate.spec"
bash "$ticks" open "$bv" "$t/big-gate.spec" > /dev/null
out="$(TICKS_NOW=2026-11-20T12:00:00Z guard_says)"
if has_text '120 offene Punkte in' "$out"; then ok "big list: the guard still warns over 120 long boxes" "120"; else bad "big list: the guard still warns over 120 long boxes" "${out:0:200}" "120 boxes"; fi
echo "== the save list and the restore file only warn, before and after blockFrom (ww3d/playbook#734) =="
cfg() { mkdir -p "$t/proj/.agents/config"; printf '{"blockFrom": "%s"}\n' "$1" > "$t/proj/.agents/config/ticks.json"; }
decision_of() { printf '%s' "$1" | jq -r .decision | tr -d '\r'; }
v="$(core_list gate-w warn)"
out="$(TICKS_NOW=2026-11-20T12:00:00Z guard_says)"
expect "no config: the save list only warns" "null" "$(decision_of "$out")"
# K1 is an own sentence (promise): it carries no duty and counts in no warning; K2, the maintainer's, does.
if has_text '1 offene Punkte in' "$out" && ! has_text 'K2' "$out"; then ok "  the warning is one line with the count of the input box only, no box text" "line"; else bad "  the warning is one line with the count of the input box only, no box text" "$out" "line"; fi
cfg 2026-11-21T0000Z
expect "  the second stop of a turn repeats no warning" "" "$(TICKS_NOW=2026-11-20T12:00:00Z TICKS_STOP_ACTIVE=true guard_says)"
reg="$t/proj/.agent/state/ticks/open"; printf '%s\n' "${v//\//\\}" > "$reg/zz-second-spelling"
out="$(TICKS_NOW=2026-11-20T12:00:00Z guard_says)"
if has_text '1 offene Punkte in' "$out" && [ ! -e "$reg/zz-second-spelling" ]; then ok "a list registered under a second spelling of its path counts once" "once"; else bad "a list registered under a second spelling of its path counts once" "$out" "once"; fi
# shellcheck disable=SC2016 # the arguments expand in the inner shell
expect "the registry spells D:\\a, D:/a and /D/a of Git Bash as one path" "/d/a /d/a /d/a" \
  "$(MSYSTEM=MINGW64 bash -c '. "$1/lib/ticks.sh"; printf "%s %s %s" "$(ticks_canon "D:\\a")" "$(ticks_canon D:/a)" "$(ticks_canon /D/a)"' _ "$hooks")"
out="$(TICKS_NOW=2026-11-21T00:00:00Z guard_says)"
expect "from blockFrom: the save list still only warns" "null 1" "$(decision_of "$out") $(printf '%s' "$out" | grep -c '1 offene Punkte in')"
v="$(core_list gate-v view)"; cfg 2026-11-21T0000Z
out="$(TICKS_NOW=2026-11-20T12:00:00Z guard_says)"
expect "an open box of the restore file only warns" "null" "$(decision_of "$out")"
expect "  the second stop of a turn lets it through without repeating it" "" "$(TICKS_NOW=2026-11-20T12:00:00Z TICKS_STOP_ACTIVE=true guard_says)"
sed -i -E 's/^- \[ \] (K[0-9]+ )/- [x] \1/' "$v"
out="$(TICKS_NOW=2026-11-21T00:00:00Z guard_says)"
expect "from blockFrom: a tick set by hand in the restore file only warns" "null" "$(decision_of "$out")"
expect "  guard --list counts the input box, a tick by hand keeps it open, the own sentence carries no duty" "1" "$(bash "$ticks" guard --list "$v")"
tool_call toolu_E
close K1 ungeprueft 'kein Traeger erreichbar' --list "$v" >/dev/null; close K2 ungeprueft 'kein Traeger erreichbar' --list "$v" >/dev/null
expect "the tool closes the restore boxes: no warning is left" "" "$(TICKS_NOW=2026-11-21T00:00:00Z guard_says)"
rm -rf "$t/proj/.agents"

echo "== legacy-check needs the time in the list name =="
printf -- '- [x] Punkt | carrier: o/r#1 -> o/r#3\n' > "$t/ohne-zeit.md"
bash "$ticks" legacy-check "$t/ohne-zeit.md" >/dev/null 2>&1; rc=$?
expect "a list name without a time is a usage error" "2" "$rc"

echo "== legacy-check --at: the time of a list whose name has none =="
new_world
printf -- '- [x] Punkt | carrier: o/r#1 -> https://github.com/o/r/issues/1#issuecomment-101\n' > "$t/ohne-zeit.md"
out="$(bash "$ticks" legacy-check "$t/ohne-zeit.md" --at 2026-11-20T1030Z 2>&1)"; rc=$?
expect "evidence newer than --at is accepted" "0" "$rc"
check_contains "  and judged" "Z1 ok    Punkt" "$out"
out="$(bash "$ticks" legacy-check --at 2026-11-20T1130Z "$t/ohne-zeit.md" 2>&1)"; rc=$?
expect "evidence older than --at is refused" "1" "$rc"
check_contains "  and counted" "refused: 1" "$out"
cp "$t/ohne-zeit.md" "$t/alt-20261120T1130Z.md"
bash "$ticks" legacy-check "$t/alt-20261120T1130Z.md" --at 2026-11-20T1030Z >/dev/null 2>&1; rc=$?
expect "--at stands before the time of the name" "0" "$rc"
for at in 2026-11-20 gestern '' 2026-13-45T9999Z 2026-02-30T1030Z 2026-11-20T10-30Z; do
  out="$(bash "$ticks" legacy-check "$t/alt-20261120T1130Z.md" --at "$at" 2>&1)"; rc=$?
  expect "--at '$at' is a usage error" "2" "$rc"
done
bash "$ticks" legacy-check "$t/alt-20261120T1130Z.md" --at >/dev/null 2>&1; rc=$?
expect "--at without a value is a usage error" "2" "$rc"
cp "$t/ohne-zeit.md" "$t/alt-20261345T9999Z.md"
bash "$ticks" legacy-check "$t/alt-20261345T9999Z.md" >/dev/null 2>&1; rc=$?
expect "a time in the name that does not exist is a usage error" "2" "$rc"

echo "== the register: a count or an entry that fails ends with 2, never drops the list (ww3d/playbook#764) =="
rp="$fix/reg-proj"; rm -rf "$rp"; mkdir -p "$rp/.agent/state"; rv="$rp/.agent/state/r1-save.md"; : > "$rv"
reg_run() { # body of the stand-in ticks_open_count -> exit of ticks_register
  CLAUDE_PROJECT_DIR="$rp" bash -c '. "$1/lib/ticks.sh"; ticks_open_count() { '"$1"'; }; ticks_register "$2"' _ "$hooks" "$rv" > /dev/null 2>&1
}
reg_run 'echo 3'; expect 'an open box: registered' '0 1' "$? $(find "$rp/.agent/state/ticks/open" -type f | grep -c .)"
reg_run 'return 1'; expect 'a count that fails: exit 2' 2 "$?"
expect '  the entry stays' 1 "$(find "$rp/.agent/state/ticks/open" -type f | grep -c .)"
rm -rf "$rp/.agent/state/ticks/open"; : > "$rp/.agent/state/ticks/open"
reg_run 'echo 3'; expect 'an entry that cannot be written: exit 2' 2 "$?"
rm -f "$rp/.agent/state/ticks/open"
reg_run 'echo 0'; expect 'no box open: exit 0, not registered' '0 0' "$? $(find "$rp/.agent/state/ticks/open" -type f 2>/dev/null | grep -c .)"

echo "== the lists of a session fold in packets: the same ledger, and past the Windows command line (ww3d/playbook#764) =="
# Seven lists, a key in several of them, one closed in some: in packets of 2 the ledger, the repair data and the ledger
# of the old lists are the same bytes as in one jq.
pk_s=pk-session; pk_p="$fix/pk-proj"; pk_d="$pk_p/.agent/state/ticks/$pk_s"; rm -rf "$pk_p"; mkdir -p "$pk_d"
for n in 1 2 3 4 5 6 7; do
  jq -n --argjson n "$n" '{version: 1, cut: $n, created: "2026-11-30T10:0\($n):00Z", title: "c", boxes: [
      {id: "K1", key: "key \($n % 3)", title: "entry \($n % 3)", kind: "promise"},
      {id: "K2", key: "key \($n)", title: "entry \($n)", kind: "message"}],
    journal: (if $n % 2 == 0 then [{box: "K1", how: "done", by: "tool", at: "2026-11-30T10:0\($n):30Z"}] else [] end)}' \
    > "$pk_d/cut-$n.json"
done
pk_run() { # packet size, out folder -> exit of the ledger and the repair
  mkdir -p "$2/w" "$2/k"
  CLAUDE_PROJECT_DIR="$pk_p" TICKS_PACK="$1" bash -c '. "$1/lib/ticks.sh"; . "$1/lib/cutlist.sh"
    ticks_ledger "$2" all > "$3/ledger.json" && cutlist_repair_all "$4" "$2" "$3/w" "$3/k"' _ "$hooks" "$pk_s" "$2" "$pk_d/cut-7.json"
}
pk_run 500 "$t/pk-one"; expect 'one jq: exit 0' 0 "$?"
pk_run 2 "$t/pk-two"; expect 'packets of 2: exit 0' 0 "$?"
expect '  the ledger holds the entries of all lists' 8 "$(jq length "$t/pk-one/ledger.json" | tr -d '\r')"
for f in ledger.json w/all.jsonl k/ledger-olds.json; do
  expect "  packets of 2, $f: the same bytes as one jq" same "$(cmp -s "$t/pk-one/$f" "$t/pk-two/$f" && echo same || echo differs)"
done
# 2,400 lists: their bare names (about 34,000 characters with the jq program) outgrow the Windows command line of
# 32,767 characters in one jq, measured from about 2,150 lists on; in packets of 500 every entry is counted.
pk_p="$fix/pk-many"; pk_d="$pk_p/.agent/state/ticks/$pk_s"; rm -rf "$pk_p"; mkdir -p "$pk_d"
for ((n = 1; n <= 2400; n++)); do
  printf '{"version":1,"cut":%d,"created":"2026-11-30T10:00:00Z","title":"c","boxes":[{"id":"K1","key":"key %d","title":"e","kind":"promise"}],"journal":[]}\n' \
    "$n" "$n" > "$pk_d/cut-$n.json"
done
out="$(CLAUDE_PROJECT_DIR="$pk_p" bash -c '. "$1/lib/ticks.sh"; ticks_ledger "$2" all length' _ "$hooks" "$pk_s" 2>&1)"
expect '2,400 lists: exit 0, every entry counted' '0 2400' "$? $(printf '%s' "$out" | tr -d '\r')"
rm -rf "$pk_p"

finish
