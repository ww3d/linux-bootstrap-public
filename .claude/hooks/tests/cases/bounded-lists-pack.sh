#!/usr/bin/env bash
# Hook suite section: bounded cut lists, second part (ww3d/playbook#767) - packing and sweeping (lib/cutpack.sh), the
# compressed carrier text, the time the further channel is asked from, and a restore without the stand check.
# Run alone: bash .claude/hooks/tests/cases/bounded-lists-pack.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# No network and no real clock: the clock is TICKS_NOW, an old file gets its time by touch.
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck disable=SC2010,SC2012,SC2154,SC2317,SC2329 # test names; globals of the sourced hooks; called stand-ins
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

c="$fix/bounded-lists-pack"; mkdir -p "$c/proj/.agent/state"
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

# --- packing cold lists, only whole or not at all ---
for n in 1 2 3 4 5; do v="$(make_cut Z "$(spec "z$n" "Z:$n")" ${zv:+"$(side "$zv")"})"; zv="$v"; done
z="$(cutlist_dir Z)"; cp "$(side "$z/cut-1.md")" "$c/z1.json"
lists() { (cd "$z" && ls cut-*.json | tr '\n' ' '); }
all5="$(lists)"
(xz() { return 1; }; TICKS_PACK_BATCH=2 cutpack_cold Z) > /dev/null 2>&1
expect "an archive that fails its test removes no list" "$all5" "$(lists)"
expect "  and leaves no file behind" "" "$(cd "$z" && ls | grep -e tar -e '\.tmp$')"
(ticks_replace() { rm -f "$1"; return 2; }; TICKS_PACK_BATCH=2 cutpack_cold Z) > /dev/null 2>&1
expect "an archive that cannot be renamed removes no list" "$all5" "$(lists)"
(rm() { case "$*" in *cut-1.json*) return 1 ;; esac; command rm "$@"; }; TICKS_PACK_BATCH=2 cutpack_cold Z) > /dev/null 2>&1
expect "a removal that fails leaves lists and archive" "$all5 yes" "$(lists) $([ -s "$z/archive-1-2.tar.xz" ] && echo yes)"
TICKS_PACK_BATCH=2 cutpack_save Z > "$c/swept.json" 2>&1
expect "the next save removes them" "cut-3.json cut-4.json cut-5.json " "$(lists)"
expect "a packed list reads from the archive" "same" "$(tar -xJOf "$z/archive-1-2.tar.xz" cut-1.json | cmp -s - "$c/z1.json" && echo same || echo differs)"
check_contains "the balance counts bytes and packed lists" '"packedLists":2' "$(cutchain_bytes Z)"
expect "the state stays used with an archive" "" "$(cutfold_check Z; printf '%s' "$cutfold_mismatch")"
rm -f "$z/fold.json"
expect "a full fold reads the packed lists" "5" "$(cutfold_ledger Z "$c/z-ledger.json" && val length "$c/z-ledger.json")"
expect "an old list that is packed is said" "1" "$(close K1 abgelegt "schon gepackt" --list "$z/cut-1.md")"
check_contains "  with the newest list" "cut-1 is packed: close the box by its id in $(ticks_canon "$z")/cut-5.md" "$(cat "$c/out")"

# --- packing and reading under the project path as Windows gives it (X:\..., ww3d/playbook#767) ---
# GNU tar takes "D:" for a host name; the archive is written from the folder and read with --force-local.
if command -v cygpath > /dev/null 2>&1; then
  for n in 1 2 3 4; do v="$(make_cut V "$(spec "v$n" "V:$n")" ${vv:+"$(side "$vv")"})"; vv="$v"; done
  wp="$(cygpath -w "$c/proj")"
  ( CLAUDE_PROJECT_DIR="$wp"; TICKS_PACK_BATCH=2 cutpack_save V > /dev/null 2>&1 )
  vd="$(cutlist_dir V)"
  expect "the project path as D:\...: the cold lists are packed" "yes" "$([ -s "$vd/archive-1-2.tar.xz" ] && echo yes || echo no)"
  expect "  and the lists of the archive are gone" "cut-3.json cut-4.json " "$(cd "$vd" && ls cut-*.json | tr '\n' ' ')"
  expect "  a full fold reads the packed lists by that path" "4" \
    "$(CLAUDE_PROJECT_DIR="$wp" bash -c '. "$1/lib/state.sh"; rm -f "$2/fold.json"; cutfold_ledger V "$3" && jq length "$3"' _ "$hooks" "$vd" "$c/v-ledger.json" | tr -d '\r')"
fi

# --- a predecessor's folder is packed up to its fold state by the next save ---
state_note_predecessor Y "$(side "$zv")"
cutpack_save Y > /dev/null 2>&1; mkdir -p "$(cutlist_dir Y)"; state_note_predecessor Y "$(side "$zv")"
cutpack_save Y > /dev/null 2>&1
expect "only the list the fold state does not hold stays on disk" "cut-5.json" "$(cd "$z" && ls cut-*.json 2>/dev/null)"
expect "  the newest one the state holds is in an archive" "yes" "$(tar -tJf "$z/archive-3-4.tar.xz" | grep -qx cut-4.json && echo yes)"

# --- a predecessor's lists after the fold state stay, and their open boxes reach the next cut ---
for n in 1 2 3 4 5 6; do v="$(make_cut P "$(spec "p$n" "P:$n")" ${pv:+"$(side "$pv")"})"; pv="$v"; done
pd="$(cutlist_dir P)"; rm -f "$pd/fold.json"; cutfold_ledger P "$c/p-ledger.json"
jq --argjson n 5 '.upTo = $n' "$pd/fold.json" > "$pd/fold.cut" && cat "$pd/fold.cut" > "$pd/fold.json"
cutpack_whole P > /dev/null 2>&1
expect "the packed lists are the ones up to the fold state, the newer one stays" "archive-1-5.tar.xz cut-6.json cut-6.md" \
  "$(cd "$pd" && ls | grep -e '^cut-' -e '^archive-' | tr '\n' ' ' | sed 's/ $//')"
pv="$(make_cut P "$(spec p7 P:new)" "$(side "$pv")")"; pv="$(make_cut P "$(spec p8 P:new2)" "$(side "$pv")")"
expect "  and a box open only in that list is still open in the next cut" "P:6" \
  "$(val '[.boxes[] | select(.key == "P:6") | .key] | first' "$(side "$pv")")"

# --- a number an archive spans is not given again ---
for n in 1 2 3; do v="$(make_cut G "$(spec "g$n" "G:$n")" ${gv:+"$(side "$gv")"})"; gv="$v"; done
gd="$(cutlist_dir G)"; cutpack_archive "$gd" cut-1.json cut-1.md cut-2.json cut-2.md cut-3.json cut-3.md > /dev/null 2>&1
expect "a folder packed whole gives the next number after the archive" "$gd/cut-4.md" "$(cutlist_reserve G)"
expect "  and the one after that" "$gd/cut-5.md" "$(cutlist_reserve G)"

# --- temp leftovers ---
w="$(cutlist_dir W)"; mkdir -p "$w"
touch -d '2000-01-01' "$w/cut-1.json.Ab12Cd" "$w/x.tmp" "$w/cut-2.json"; touch "$w/cut-3.json.Ef34Gh"
mkdir -p "$w/cut-2.json.lock"; echo $$ > "$w/cut-2.json.lock/pid"
expect "nothing is swept where a lock is held" "0" "$(cutpack_sweep W)"
rm -rf "$w/cut-2.json.lock"
expect "old leftovers are swept" "2" "$(cutpack_sweep W)"
expect "  a fresh one and the lists stay" "cut-2.json cut-3.json.Ef34Gh " "$(cd "$w" && ls | tr '\n' ' ')"

# --- the bytes of a session and the leftovers a save sweeps are counted ---
bd="$(cutlist_dir B)"; mkdir -p "$bd/sub"; head -c 1000 /dev/zero > "$bd/a.bin"; head -c 234 /dev/zero > "$bd/sub/b.bin"
head -c 100 /dev/zero > "$c/proj/.agent/state/B-restore.md"; printf 'cut-1.json\ncut-1.json\ncut-2.json\n' > "$bd/packed.txt"
check_contains "the balance sums the bytes of the folder and the read file" '"stateBytes":1367,' "$(cutchain_bytes B)"
check_contains "  and counts a list packed twice once" '"packedLists":2}' "$(cutchain_bytes B)"
sd="$(cutlist_dir S)"; mkdir -p "$sd"; touch -d '2000-01-01' "$sd/cut-1.json.Ab12Cd" "$sd/y.tmp"
expect "a save names the swept leftovers in its line" '{"swept":2}' "$(cutpack_save S 2>/dev/null)"

# --- the carrier text, compressed ---
h="$c/hay"; mkdir -p "$h" "$c/load" "$c/load-old"; printf 'k1\to/r#1\n' > "$h/refs.tsv"; printf 'body of one\n' > "$h/k1.md"
state_carriers_save "$h" "$c/car/carriers.txt" o/r#1
expect "the carrier text is stored compressed only" "carriers.txt.gz " "$(cd "$c/car" && ls | tr '\n' ' ')"
state_carriers_load "$c/car/carriers.txt" "$c/load"; check_contains "  and loads" "body of one" "$(cat "$c/load/k1.md")"
gzip -dc "$c/car/carriers.txt.gz" > "$c/old-carriers.txt"
state_carriers_load "$c/old-carriers.txt" "$c/load-old"; check_contains "an uncompressed file loads too" "body of one" "$(cat "$c/load-old/k1.md")"
printf '{"checkedAt":"2026-11-25T11:30:00Z"}' > "$c/state.json"
expect "no save before: the channel is asked for all" "" "$(state_since Q "$c/none.json")"
expect "the channel is asked since the last save" "2026-11-25T1130Z" "$(state_since Q "$c/state.json")"
expect "  and without a list the caller's stdin is not read" "2026-11-25T1130Z" \
  "$(state_since Q "$c/state.json" <<< '{"boxes":[{"state":" ","at":"2000-01-01T0000Z"}]}')"

# --- a restore asks no forge for the stand of the references ---
g="$c/gather"; mkdir -p "$g"; : > "$c/stale.called"
(state_stale() { echo stale >> "$c/stale.called"; }; resolve_snapshot() { echo snap >> "$c/stale.called"; }
  gh() { return 1; }; state_changed() { :; }; state_carriers_load() { return 0; }; state_match() { :; }
  state_restore_gather "$g" "" 1 "" "" o/r#1) > /dev/null 2>&1
expect "the gathering runs no stand check" "" "$(cat "$c/stale.called")"

finish
