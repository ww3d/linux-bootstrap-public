#!/usr/bin/env bash
# Hook suite section: bounded cut lists, the fold state of cold lists (ww3d/playbook#767, lib/cutfold.sh).
# Run alone: bash .claude/hooks/tests/cases/bounded-lists.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# No network and no real clock: the clock is TICKS_NOW, an old file gets its time by touch.
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck disable=SC2154 # globals of the sourced hooks
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

c="$fix/bounded-lists"; mkdir -p "$c/proj/.agent/state"
export CLAUDE_PROJECT_DIR="$c/proj" TICKS_TRANSCRIPT="$c/transcript.jsonl" TICKS_NOW="2026-11-25T12:00:00Z"
: > "$TICKS_TRANSCRIPT"
# shellcheck source=SCRIPTDIR/../../lib/state.sh
. "$hooks/lib/state.sh"
close() { ticks_tx_call "tc-$RANDOM$RANDOM" "$TICKS_TRANSCRIPT"; bash "$hooks/ticks.sh" close "$@" > "$c/out" 2>&1; echo $?; }
side() { ticks_side "$1"; }
val() { jq -r "$1" "$2" | tr -d '\r'; }
box() { val "first(.boxes[] | select(.key == \"$2\")) | .id" "$(side "$1")"; } # view, key -> id
spec() { # title, keys... -> a spec file on stdout's path
  local f="$c/spec-$RANDOM$RANDOM.json" t="$1"; shift
  jq -n --arg t "$t" '{title: $t, gate: "view", sections: [{title: "History without a carrier", text: "x"}],
    boxes: [$ARGS.positional[] | {key: ., title: "box \(.)", section: "History without a carrier", rule: "core", core: "kern \(.)", kind: "message"}]}' \
    --args "$@" > "$f"
  printf '%s' "$f"
}
make_cut() { # session, spec, olds... -> the view
  local v s="$1" sp="$2"; shift 2
  v="$(cutlist_reserve "$s")" && cutlist_build "$v" "$sp" "$s" save "" 0 "$@" && printf '%s' "$v"
}
both() { # session -> "same" where the fold state and the lists after it give the ledger of all lists
  cutfold_ledger "$1" "$c/fold-ledger.json" || return 2
  ticks_ledger "$1" all > "$c/all-ledger.json" || return 2
  [ "$(jq -S . "$c/fold-ledger.json")" = "$(jq -S . "$c/all-ledger.json")" ] && echo same || echo differs
}

# --- the fold state: closings, boxes carried on, a repair and a predecessor's list ---
p="$(make_cut P "$(spec pred P:a P:b)")"
v="$(make_cut F "$(spec 1 F:1)" "$(side "$p")")"
for n in $(seq 2 30); do
  v="$(make_cut F "$(spec "$n" "F:$n")" "$(side "$v")")"
  [ $((n % 3)) -ne 0 ] || close "$(box "$v" "F:$((n - 1))")" abgelegt "Stand $n erledigt" --list "$v" > /dev/null
  if [ "$n" = 20 ]; then # a list that dropped a box: the next cut repairs it
    jq 'del(.boxes[] | select(.key == "F:19"))' "$(side "$v")" > "$c/drop.json" && cat "$c/drop.json" > "$(side "$v")"
  fi
done
d="$(cutlist_dir F)"
present_file "a cut writes the fold state" "$d/fold.json"
expect "the dropped box came back" "1" "$(val '[.boxes[] | select(.key == "F:19")] | length' "$(side "$v")")"
# Built while the list before was still the newest and registered: the state ends one list earlier.
expect "the state covers the cold lists" "28" "$(val .upTo "$d/fold.json")"
expect "fold state and rest give the ledger of all lists" "same" "$(both F)"
cp -p "$d/fold.json" "$c/fold.keep"
jq 'del(.led["F:2"])' "$c/fold.keep" > "$d/fold.json"
expect "counter-proof: a state that lost a key differs" "differs" "$(both F)"
cp -p "$c/fold.keep" "$d/fold.json"
cutfold_check F; expect "an untouched state is used" "29 " "$cutfold_upto $cutfold_mismatch"
printf ' \n' >> "$d/cut-5.json"
cutfold_check F; expect "a folded list that changed makes the state unused" "0 cut-5 changed after it was folded" "$cutfold_upto $cutfold_mismatch"
v="$(make_cut F "$(spec 33 F:33)" "$(side "$v")")"
expect "the cut after it says so in its list" "cut-5 changed after it was folded" "$(val .foldMismatch "$(side "$v")")"
check_contains "  and in its balance" '"foldMismatch":"cut-5 changed' "$(cutlist_balance "$v")"
expect "  and the state is folded anew" "same" "$(both F)"
mv "$d/cut-6.json" "$c/cut-6.away"
cutfold_check F; expect "a folded list gone without an archive makes the state unused" "cut-6 is gone without an archive" "$cutfold_mismatch"
mv "$c/cut-6.away" "$d/cut-6.json"
printf 'broken' > "$d/fold.json"
expect "an unreadable state folds all lists again" "same" "$(both F)"

finish
