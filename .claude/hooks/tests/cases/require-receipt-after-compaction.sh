#!/usr/bin/env bash
# Hook suite section: require-receipt.sh, the turn end after a compaction
# Run alone: bash .claude/hooks/tests/cases/require-receipt-after-compaction.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
use_receipt_proj
export CLAUDE_PROJECT_DIR="$receipt_proj"

echo "== require-receipt.sh: the turn end after a compaction only warns (ww3d/playbook#487, #734) =="
rc_proj="$fix/rr-proj"; rc_state="$rc_proj/.agent/state"; mkdir -p "$rc_state" "$cs_gate"
rr() { # session, [stop_hook_active] -> global rr_v ALLOW, BLOCK or WARN, the raw output in rr_out
  rr_out="$(stop_in "$fix/no-receipt.jsonl" "${2:-false}" "$1" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$rc_proj" bash "$stop" 2>&1)"
  if has_text '"decision":"block"' "$rr_out"; then rr_v=BLOCK
  elif has_text 'systemMessage' "$rr_out"; then rr_v=WARN
  elif [ -z "$rr_out" ]; then rr_v=ALLOW; else rr_v="ERR $rr_out"; fi
}
# The restore file is a list of the tick tool: rr_file writes it as restore-compact-state.sh does (session, boxes).
rr_list() { # session, restore text
  printf '%s\n' "$2" > "$rc_state/$1-restore.in"
  mkdir -p "$rc_state/$1-match"
  # The arguments expand in the inner shell; a shell of its own keeps shellcheck out of the library.
  # shellcheck disable=SC2016
  CLAUDE_PROJECT_DIR="$rc_proj" bash -c '. "$1/lib/state.sh" && state_restore_list "$2" "$3" "$4" compact "$4" "" "$5"' _ "$hooks" \
    "$rc_state/$1-restore.in" "$rc_state/$1-restore.md" "$1" "$rc_state/$1-match"
}
rr_file() { rr_list "$1" "$(printf '# Restore\n\n## History without a carrier\n\n%s' "$2")"; }
rr_lock() { printf 'from=0\nto=1\nneed=compact.restore %s\n' "$rc_state/$1-restore.md" > "$cs_gate/$1-compact-lock"; }
rr_close() { # session, ids... -> each closed "ungeprueft" with the tool, in a tool call of its own
  local s="$1" id; shift
  for id in "$@"; do
    ticks_tx_call "toolu_${s}_$id" "$fix/$s-tool.jsonl"
    (TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$rc_proj" TICKS_TRANSCRIPT="$fix/$s-tool.jsonl" \
      bash "$hooks/ticks.sh" close "$id" ungeprueft 'im Test geschlossen' --list "$rc_state/$s-restore.md" > /dev/null 2>&1)
  done
}
rr_file rr1 '- [ ] L1 2026-11-12T1001Z human: erledigt'; rr_lock rr1
rr rr1; expect 'restore unread: the turn end only warns' WARN "$rr_v"
check_contains 'restore unread: the warning says so' 'Nach der Verdichtung' "$rr_out"
check_contains 'restore unread: it names the file' 'Nach der Verdichtung ungelesen' "$rr_out"
for w in helper cross-check; do check_not_contains "restore unread: the stop names no $w" "$w" "$rr_out"; done
rr rr1 true; expect 'restore unread: the second stop of the turn repeats no warning' ALLOW "$rr_v"
: > "$cs_gate/rr1-read-main-compact.restore"
rr_close rr1 K1
rr rr1; expect 'restore read, every box closed with the tool: no warning' ALLOW "$rr_v"
# An own sentence (promise) carries no duty: the open box is a sentence of the maintainer.
rr_file rr2 '- [ ] L4 2026-11-12T1004Z human: Melde den Stand.'; rr_lock rr2; : > "$cs_gate/rr2-read-main-compact.restore"
rr rr2; expect 'restore read, a box open: the turn end only warns' WARN "$rr_v"
check_contains 'a box open: the warning counts it' '1 offene Punkte in' "$rr_out"
check_contains 'a box open: the warning names the tool' 'schliessen mit bash .claude/hooks/ticks.sh close' "$rr_out"
check_not_contains 'a box open: no warning as unread' 'Nach der Verdichtung ungelesen' "$rr_out"
rr rr2 true; expect 'a box open: the second stop repeats no warning' ALLOW "$rr_v"
rm -f "$cs_gate/rr2-compact-lock"
rm -f "$cs_gate/rr2-ticks-warned" # the same count is silent; a fresh memory shows the warning still comes
rr rr2; expect 'a box open without a lock: the turn end still warns' WARN "$rr_v"
# The boxes stand in the cut list the read file names; the tick by hand goes there.
rr2_cut="$(sed -n 's/^List of this cut: \(.*\) - close its boxes there.*$/\1/p' "$rc_state/rr2-restore.md" | tr -d '\r')"
sed -i -E 's/^- \[ \] (K1 .*)$/- [x] \1 -> ww3d\/playbook#487/' "$rr2_cut"
check_contains 'a tick by hand: it stands in the cut list' '- [x] K1 ' "$(cat "$rr2_cut")"
rr rr2; expect 'a tick by hand changes no count: no new warning' ALLOW "$rr_v"
rm -f "$cs_gate/rr2-ticks-warned"
rr rr2; expect 'a tick set by hand still warns' WARN "$rr_v"
rr_close rr2 K1
rr rr2; expect 'the box closed with the tool: no warning' ALLOW "$rr_v"
rr rr3; expect 'no lock and no restore file: no warning' ALLOW "$rr_v"
rr_file rr4 '- [ ] L1 2026-11-12T1001Z human: offen'
rr rr5; expect "another session's open box warns nothing here" ALLOW "$rr_v"
rr ''; expect 'no session id: an open box of a save list or restore file warns nothing' ALLOW "$rr_v"
rr_close rr4 K1
# Boxes count only in the history and the changed carriers; a "- [ ]" line quoted in a helper result is text.
rr_quoted() { # session, history box, carrier box -> a restore file whose helper result quotes two boxes
  rr_list "$1" "$(printf '# Restore\n\n## History without a carrier\n\n%s\n\n## Carriers changed since checked\n\n%s\n\n## Helper results since the cursor\n\n### L9 2026-11-12T1009Z\n\nBefund:\n- [ ] x\n- [ ] x\n\n## Tool additions\n\n_none_' \
    "$2" "$3")"
}
rr_quoted rr6 '- [ ] L4 2026-11-12T1004Z human: Melde den Stand.' '- [ ] ww3d/demo#7 changed since 2026-11-12T10:00:00Z: Export (changes at 2026-11-12T10:30:00Z)'
rr rr6; expect 'quoted boxes in a helper result: the real boxes warn' WARN "$rr_v"
check_contains 'quoted boxes in a helper result: only the history and the carrier box count' '2 offene Punkte in' "$rr_out"
expect 'quoted boxes in a helper result: the quote stays text in its section of the whole stand' 2 "$(cs_sect 'Helper results since the cursor' "$rc_state/rr6-restore-all.md"| grep -c '^- \[ \] x$')"
rr_close rr6 K1
rr rr6; expect 'an open box of a changed carrier still warns' WARN "$rr_v"
rr_close rr6 K2
rr rr6; expect 'every real box closed, two quoted in a helper result: no warning' ALLOW "$rr_v"
# The plain file restore-compact-state.sh leaves when the list could not be built: its open box warns.
printf '# Restore\n\n## History without a carrier\n\n- [ ] L1 2026-11-12T1001Z human: offen\n\n## Helper results since the cursor\n\n- [ ] x\n' > "$rc_state/rr7-restore.md"
rr_lock rr7; : > "$cs_gate/rr7-read-main-compact.restore"
rr rr7; expect 'a plain restore file without its list: an open box only warns' WARN "$rr_v"
check_contains 'a plain restore file: the warning counts its box' '1 offene Punkte in' "$rr_out"
sed -i -E 's/^- \[ \] L1 /- [x] L1 /' "$rc_state/rr7-restore.md"
rr rr7; expect 'a plain restore file without its list: no open box, no warning' ALLOW "$rr_v"
# What cannot be read holds, never frees: the plain restore file counts one open, the lock names itself, an
# unreadable register folder lets the count run (ww3d/playbook#764).
rm -f "$cs_gate/rr7-ticks-warned" "$cs_gate/rr7-receipt-warned"
if lock_read "$rc_state/rr7-restore.md"; then
  rr rr7; unlock_read "$rc_state/rr7-restore.md"
  expect 'a plain restore file that cannot be read: the turn end warns' WARN "$rr_v"
  check_contains '  and counts one open' '1 offene Punkte in' "$rr_out"
else ok 'a plain restore file that cannot be read: skipped, this user reads every file' -; fi
rr_file rr8 '- [ ] L1 2026-11-12T1001Z human: erledigt'; rr_lock rr8; : > "$cs_gate/rr8-read-main-compact.restore"; rr_close rr8 K1
rr rr8; expect 'every box closed, the restore read: no warning' ALLOW "$rr_v"
if lock_read "$cs_gate/rr8-compact-lock"; then
  rr rr8; unlock_read "$cs_gate/rr8-compact-lock"
  expect 'a lock that cannot be read: the turn end warns' WARN "$rr_v"
  check_contains '  and names it as unread' 'Nach der Verdichtung ungelesen: ' "$rr_out"
  check_contains '  the lock itself' rr8-compact-lock "$rr_out"
else ok 'a lock that cannot be read: skipped, this user reads every file' -; fi
rr_file rr9 '- [ ] L1 2026-11-12T1001Z human: offen'; rr_lock rr9; : > "$cs_gate/rr9-read-main-compact.restore"
rr rr9; expect 'a box open: the turn end warns' WARN "$rr_v"
printf 'cut=compact\nfrom=0\nstopHolds=0\n' > "$cs_gate/rr9-cut-pending"
reg="$rc_proj/.agent/state/ticks/open"
if lock_read "$reg"; then
  rr rr9; unlock_read "$reg"
  present_file 'a register folder that cannot be read: the cut marker stays' "$cs_gate/rr9-cut-pending"
  check_line '  the open box holds it' 'stopHolds=1' "$(cat "$cs_gate/rr9-cut-pending" 2>/dev/null)"
else ok 'a register folder that cannot be read: skipped, this user reads every folder' -; fi
rm -f "$cs_gate/rr9-cut-pending"; rr_close rr9 K1
# The list the restore names, gone while registered: the count reads none of this cut, so it is unknown and holds.
rr_file rr10 '- [ ] L1 2026-11-12T1001Z human: offen'; rr_lock rr10; : > "$cs_gate/rr10-read-main-compact.restore"
rr10_cut="$(sed -n 's/^List of this cut: \(.*\) - close its boxes there.*$/\1/p' "$rc_state/rr10-restore.md" | tr -d '\r')"
mv "${rr10_cut%.md}.json" "$fix/rr10-side.json"
printf 'cut=compact\nfrom=0\nstopHolds=0\n' > "$cs_gate/rr10-cut-pending"
rr rr10
present_file 'the named list gone: the cut marker stays' "$cs_gate/rr10-cut-pending"
check_line '  held as unknown' 'stopHolds=1' "$(cat "$cs_gate/rr10-cut-pending" 2>/dev/null)"
mv "$fix/rr10-side.json" "${rr10_cut%.md}.json"; rm -f "$cs_gate/rr10-cut-pending"; rr_close rr10 K1

finish
