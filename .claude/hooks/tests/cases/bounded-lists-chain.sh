#!/usr/bin/env bash
# Hook suite section: bounded cut lists, closing in the newest list and the chain over the closed keys
# (ww3d/playbook#767, lib/cutlist.sh cutlist_redirect and lib/cutchain.sh).
# Run alone: bash .claude/hooks/tests/cases/bounded-lists-chain.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# No network and no real clock: the clock is TICKS_NOW.
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

c="$fix/bounded-lists-chain"; mkdir -p "$c/proj/.agent/state"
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

# --- closing in an older list goes to the newest ---
r1="$(make_cut R "$(spec r R:a R:b R:c)")"
close "$(box "$r1" R:a)" abgelegt "a war nur ein Stand" --list "$r1" > /dev/null
r2="$(make_cut R "$(spec r2 R:d)" "$(side "$r1")")"
cp "$(side "$r1")" "$c/r1.before"
id1="$(box "$r1" R:c)"; id2="$(box "$r2" R:c)"
printf 'List of this cut: %s - close its boxes there; this file is not updated.\n' "$r1" > "$c/proj/.agent/state/R-save.md"
expect "close through an old read file works" "0" "$(close "$id1" abgelegt "c ist ueberholt" --list "$c/proj/.agent/state/R-save.md")"
check_contains "  and names the redirect" "$id1 in cut-1 -> $id2 in cut-2" "$(cat "$c/out")"
expect "  the box is closed in the newest list" "x" "$(val "$ticks_state_jq with_state | .boxes[] | select(.key == \"R:c\") | .state" "$(side "$r2")")"
expect "  the old list is not written" "same" "$(cmp -s "$c/r1.before" "$(side "$r1")" && echo same || echo differs)"
cp "$(side "$r2")" "$c/r2.before"
expect "a box not open in the newest list: exit 0" "0" "$(close "$id1" abgelegt "noch einmal" --list "$r1")"
check_contains "  it is said" "is not open in cut-2 any more, nothing written" "$(cat "$c/out")"
expect "  and nothing written" "same" "$(cmp -s "$c/r2.before" "$(side "$r2")" && echo same || echo differs)"
check_contains "check of an old list checks the newest" "cut-1 -> cut-2" "$(bash "$hooks/ticks.sh" check --list "$r1" 2>&1)"

# --- the chain over the closed keys ---
r3="$(make_cut R "$(spec r3)" "$(side "$r2")")"
expect "closings and a redirect keep the chain whole" "null" "$(val .chainBreak "$(side "$r3")")"
expect "  the link counts the closed keys" "2" "$(val .sealed.n "$(side "$r3")")"
expect "  and the keys new at this cut" "1" "$(val .sealed.new "$(side "$r3")")"
check_contains "  the balance carries the link" '"closed":{"list":3,' "$(cutlist_balance "$r3")"
jq 'del(.boxes[] | select(.key == "R:a")) | .closedKeys -= ["R:a"]' "$(side "$r3")" > "$c/lost.json"
cp "$(side "$r3")" "$c/r3.keep"; cat "$c/lost.json" > "$(side "$r3")"
r4="$(make_cut R "$(spec r4)" "$(side "$r3")")"
check_contains "a closed key that left the lists breaks the chain" "closed no longer, the first: R:a" "$(val .chainBreak "$(side "$r4")")"
: > "$c/empty"; state_self_check R R "$c/empty" "$c/empty" > "$c/check.json"
check_contains "  and the self-check says it" "closed no longer" "$(val '.check | tostring' "$c/check.json")"
sed 's/"R:c"/"R:z"/g' "$(side "$r4")" > "$c/foreign.json"; cat "$c/foreign.json" > "$(side "$r4")"
r5="$(make_cut R "$(spec r5)" "$(side "$r4")")"
check_contains "a foreign key at the same count breaks it too" "closed no longer" "$(val .chainBreak "$(side "$r5")")"
n1="$(make_cut O "$(spec o O:a O:b)")"; close K1 abgelegt "o nur ein Stand" --list "$n1" > /dev/null
n1="$(make_cut O "$(spec o2)" "$(side "$n1")")"
: > "$c/N.jsonl"; state_revive_run() { # new session, old session, old view -> the new view
  local nd; nd="$(cutlist_dir "$1")"; mkdir -p "$nd"
  sed "s/\"$2:/\"$1:/g" "$(side "$3")" > "$nd/cut-2.json"
  state_revive_seal "$1" "$2" "$nd/cut-2.json" 2 "$(side "$3")" && printf '%s' "$nd/cut-2.md"
}
nv="$(state_revive_run N O "$n1")"
expect "a revive with renamed keys keeps the chain whole" "null O" "$(val '"\(.chainBreak) \(.sealed.renamed)"' "$(side "$nv")")"
work="$c/seal"; mkdir -p "$work"
cutchain_seal N "$(side "$nv")" 3 "$work" "$(side "$n1")"
check_contains "counter-proof: without the rename the chain breaks" "closed" "$(cat "$work/seal.break")"
printf '{"closedKeys":["k\\r"],"boxes":[],"journal":[]}' > "$c/cr.json"; printf '{"closedKeys":["k"],"boxes":[],"journal":[]}' > "$c/lf.json"
expect "a carriage return does not change the hash" "$(cutchain_keys "$c/lf.json" | sha256sum)" "$(cutchain_keys "$c/cr.json" | sha256sum)"

# --- a box the check opened again leaves the set with its reason ---
loss() { # session, with a journal entry ("yes" or "no") -> the break of the cut after the loss
  local s="$1" a1 a2 a3 id
  a1="$(make_cut "$s" "$(spec e "$s:a")")"; id="$(box "$a1" "$s:a")"; close "$id" abgelegt "a erledigt" --list "$a1" > /dev/null
  a2="$(make_cut "$s" "$(spec e2)" "$(side "$a1")")"; cp "$(side "$a2")" "$c/$s.keep"
  jq --arg id "$id" --arg k "$s:a" --arg j "$2" '.closedKeys -= [$k] | .boxes += [{id: $id, key: $k, title: "box a", kind: "message", section: "History without a carrier", rule: "core", core: "kern a"}]
    | if $j == "yes" then .journal += [{box: $id, how: "reopened", at: "2026-11-25T11:00:00Z"}] else . end' "$c/$s.keep" > "$c/$s.json"
  cat "$c/$s.json" > "$(side "$a2")"
  a3="$(make_cut "$s" "$(spec e3)" "$(side "$a2")")"; val '"\(.chainBreak) \(.sealed.reopened)"' "$(side "$a3")"
}
expect "a box the check opened again does not break the chain" "null 1" "$(loss E yes)"
check_contains "counter-proof: the same loss without that entry breaks it" "closed no longer, the first: F:a" "$(loss F no)"

finish
