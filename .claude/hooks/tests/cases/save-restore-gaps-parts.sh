#!/usr/bin/env bash
# Hook suite section: the gaps of save and restore (ww3d/playbook#672) - the read file of a large history, at most
# 10,000 bytes and no read parts (ww3d/playbook#750), and the truth receipt after a restore.
# Run alone: bash .claude/hooks/tests/cases/save-restore-gaps-parts.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text and commands as text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../save-restore-gaps-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../save-restore-gaps-setup.sh"

# The restore marks and the project's state folder the cases write into.
mkdir -p "$cs_gate" "$cs_proj/.agent/state"

echo "== restore: a large history keeps the read file at 10,000 bytes, read in one read, no parts (ww3d/playbook#750) =="
# Four inputs of 300 lines: one argument stays under the 32 KB of a Windows command line. Up to ww3d/playbook#750 a file
# above 25,000 tokens was named in read parts; the read file now has at most 10,000 bytes whatever the history.
big="$(printf 'Satz Nummer %s ueber den Stand der Arbeit, lang genug fuer viele Zeilen.\n' $(seq 1 300))"
fresh; { human 'Kurz.'; } > "$g/p-small.jsonl"
fresh; { human "$big"; human "$big"; said 'Ich melde den Stand Kranichzug.'; human "$big"; human "$big"; } > "$g/p-big.jsonl"
printf 'instructed=1\n' > "$cs_gate/p1-compact-rules"; out="$(cs_restore p1 "$g/p-small.jsonl" 2>&1)"
check_not_contains 'small history: no part hint' 'in these parts' "$out"
check_contains 'small history: the hint names the bytes and the limit' 'bytes, at most 10,000;' "$out"
printf 'instructed=1\n' > "$cs_gate/p2-compact-rules"; out="$(cs_restore p2 "$g/p-big.jsonl" 2>&1)"
f="$(cs_rfile p2)"; size="$(wc -c < "$f" | tr -d ' ')"
expect 'large history: the read file has at most 10,000 bytes' yes "$([ "$size" -le 10000 ] && echo yes || echo "$size")"
check_not_contains 'large history: no part hint' 'in these parts' "$out"
check_contains 'large history: the hint names the bytes of the read file' "($size bytes, at most 10,000;" "$out"
check_contains 'large history: the read file names where the older sentences stand' \
  "p2-restore-all.md, section \"The maintainer's sentences since the cursor\"" "$(cat "$f")"
expect 'large history: the whole stand holds all four inputs verbatim' 4 \
  "$(grep -c '^> Satz Nummer 300 ueber den Stand der Arbeit, lang genug fuer viele Zeilen\.$' "$(cs_afile p2)")"
lk_read p2 "$f" "" "$cs_proj"
present_file 'large history: reading the read file whole in one read lifts the read duty' "$cs_gate/p2-read-main-compact.restore"
# Between 25,000 tokens and 60 KB, which got parts before: one read file of at most 10,000 bytes as well.
fresh; { human "$big"; said 'Ich melde den Stand Kranichzug.'; human "$big"; } > "$g/p-mid.jsonl"
printf 'instructed=1\n' > "$cs_gate/p3-compact-rules"; out="$(cs_restore p3 "$g/p-mid.jsonl" 2>&1)"
mid="$(wc -c < "$(cs_rfile p3)" | tr -d ' ')"
expect 'mid history: the read file has at most 10,000 bytes' yes "$([ "$mid" -le 10000 ] && echo yes || echo "$mid")"
check_not_contains 'mid history: no part hint' 'in these parts' "$out"

echo "== a restore asks no forge for the stand of the references, it names the last save's check (ww3d/playbook#767) =="
new_world
fresh; { human 'Weiter.'; said 'Gut.'; } > "$g/r.jsonl"
rst() { # session, transcript
  jq -n '{cursor: {line: 1, uuid: "x"}, checked: "2026-11-21T0900Z", checkedAt: "2026-11-21T09:00:00Z", carriers: ["o/r#1"]}' \
    > "$cs_proj/.agent/state/$1.json"
  # The carrier text the last save read (ticks/<session>/carriers.txt, the uncompressed form): the restore reads the
  # carriers from it, not from the forge (ww3d/playbook#750, decision 3).
  mkdir -p "$cs_proj/.agent/state/ticks/$1"
  printf '# carriers.txt of the test stand-in\n# carriers: o/r#1\n# separator: @@carrier-test\n@@carrier-test o_r_1\to/r#1\n%s\n' \
    "$carrier_body" > "$cs_proj/.agent/state/ticks/$1/carriers.txt"
  printf 'instructed=1\n' > "$cs_gate/$1-compact-rules"
  cs_restore "$1" "$2" "$g/bin:$PATH" > /dev/null 2>&1
}
changed() { cs_sect 'Carriers changed since checked' "$(cs_afile "$1")"; }
PLAYBOOK_CARRIER_TEXT_CMD="bash $g/channel.sh" rst t1 "$g/r.jsonl"
check_line 'restore: the stand was checked by the last save' 'stand checked at 2026-11-21T0900Z by the last save' "$(changed t1)"
check_not_contains '  a box that contradicts its reference is no box of the restore' '- [ ] stale:' "$(changed t1)"
expect '  and no state of a reference is asked' 0 "$(grep -c '^api graphql' "$GH_DOUBLE_WORLD.calls" 2>/dev/null || true)"

finish
