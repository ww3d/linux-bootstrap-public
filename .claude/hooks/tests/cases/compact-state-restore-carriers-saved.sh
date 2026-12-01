#!/usr/bin/env bash
# Hook suite section: restore-compact-state.sh after a save with exit 0, where the carriers are not checked, and the
# own writes that name no repo (ww3d/playbook#487)
# Run alone: bash .claude/hooks/tests/cases/compact-state-restore-carriers-saved.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../compact-state-restore-carriers-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../compact-state-restore-carriers-setup.sh"

echo "== restore-compact-state.sh: after a save, carriers not checked, own writes to the own repo (ww3d/playbook#487) =="
# The forge lists ww3d/demo with no change since any checkedAt of the cases below.
since ww3d_demo '[{"number":7,"title":"Export Seidenreiher","updated_at":"2026-11-12T09:00:00Z"}]'
comments ww3d_demo_7 '[]'

# A save with exit 0, then the compaction: the maintainer's sentence of the saved stretch stands at the carrier,
# not in the restore file.
ts="$fix/cr6.jsonl"; fresh
{ human 'Setz den Grenzwert Wieselbau bitte auf vierzig.'; said 'Erledigt, Grenzwert Wieselbau steht jetzt auf vierzig.'; } > "$ts"
body ww3d_demo_9 '- [x] Setz den Grenzwert Wieselbau bitte auf vierzig.
- [x] Erledigt, Grenzwert Wieselbau steht jetzt auf vierzig.'
out="$(cd "$proj" && PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
  CLAUDE_CODE_SESSION_ID=cr6 bash "$hooks/session-state.sh" save --carrier ww3d/demo#9 --transcript "$ts" 2>&1)"; rc=$?
expect 'saved stretch: save ends with 0' 0 "$rc"
{ boundary; summary 'Summary: Wieselbau.'; } >> "$ts"
cr_run cr6 "$ts"
check_not_contains "saved stretch: the maintainer's sentence is not among the sentences" 'Wieselbau' \
  "$(cs_sect "The maintainer's sentences since the cursor" "$f")"
check_not_contains "saved stretch: the maintainer's sentence is no box" 'Wieselbau' "$(cs_sect 'History without a carrier' "$f")"
check_not_contains 'history: the error file of the carrier fetch is no linked carrier' 'linked not read: hay' "$(cs_sect 'History without a carrier' "$f")"
check_contains "saved stretch: it stands in the carrier's body" 'Setz den Grenzwert Wieselbau bitte auf vierzig.' "$(cat "$forge/ww3d_demo_9.md")"

# Without gh, or with a checkedAt that is no ISO time, the section says why it was not checked.
nogh=""
IFS=: read -r -a dirs <<<"$PATH"
for d in "${dirs[@]}"; do [ -x "$d/gh" ] || [ -x "$d/gh.exe" ] || nogh="${nogh:+$nogh:}$d"; done
cs_state "$proj" cr7 1 2026-11-12T1000Z 2026-11-12T10:00:00Z ww3d/demo#7
restore_event cr7 "$tr_" | PATH="$nogh" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" "$BASH" "$restore_cs" >/dev/null 2>&1
cc="$(cs_sect 'Carriers changed since checked' "$(cs_afile cr7 "$proj")")"
check_line 'no gh: the carriers are not checked, with the cause' 'carriers changed: not checked (gh not found)' "$cc"
check_not_contains 'no gh: no claim that nothing changed' '_no carrier changed by another hand_' "$cc"
cs_state "$proj" cr8 1 2026-11-12T1000Z gestern ww3d/demo#7
cr_run cr8 "$tr_"
cc="$(cs_sect 'Carriers changed since checked' "$f")"
check_line 'checkedAt no ISO time: the carriers are not checked, with the cause' \
  "carriers changed: not checked (checkedAt 'gestern' is no ISO time)" "$cc"
check_not_contains 'checkedAt no ISO time: no claim that nothing changed' '_no carrier changed by another hand_' "$cc"

# Own writes without owner/repo go to the checkout's own repo, read from its origin.
home="$fix/cr-home"; mkdir -p "$home"
git -C "$home" init -q 2>/dev/null; git -C "$home" remote add origin https://github.com/ww3d/demo.git 2>/dev/null
cr_home() { # session, transcript -> restore under the repo with origin ww3d/demo, the whole stand in global f
  restore_event "$1" "$2" | PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$home" \
    "$BASH" "$restore_cs" >/dev/null 2>&1
  f="$(cs_afile "$1" "$home")"
}
own_bash() { # session, carrier, command -> an own Bash write at 11:40, the carrier changed at 11:40, global cc
  local r="${2%#*}" n="${2#*#}"
  fresh
  { said 'Gesichert.'
    js "$3"; TX_TS=2026-11-12T11:40:00.000Z call toolu_h1 Bash "{\"command\":$REPLY}"
    TX_TS=2026-11-12T11:40:00.000Z result toolu_h1 'ok'; } > "$fix/$1.jsonl"
  cs_state "$home" "$1" 1 2026-11-12T1000Z 2026-11-12T10:00:00Z "$2"
  since "${r//\//_}" "[{\"number\":$n,\"title\":\"Export Kranich\",\"updated_at\":\"2026-11-12T11:40:00Z\"}]"
  comments "${r//\//_}_$n" '[{"created_at":"2026-11-12T11:40:00Z","updated_at":"2026-11-12T11:40:00Z"}]'
  cr_home "$1" "$fix/$1.jsonl"
  cc="$(cs_sect 'Carriers changed since checked' "$f")"
}
own_bash cr9 ww3d/demo#487 'gh issue comment 487 --body x'
check_line 'own repo: gh issue comment without --repo is an own write' '_no carrier changed by another hand_' "$cc"
own_bash cr10 ww3d/demo#487 'gh api -X POST repos/{owner}/{repo}/issues/487/comments -f body=x'
check_line 'own repo: gh api on repos/{owner}/{repo} is an own write' '_no carrier changed by another hand_' "$cc"
own_bash cr11 ww3d/demo#487 'gh issue comment 487 -R other/x --body x'
expect 'own repo: gh issue comment with -R to another repo is no own write' 1 "$(grep -c '^- \[ \] ww3d/demo#487 changed' <<<"$cc")"
own_bash cr12 ww3d/else#487 'gh issue comment 487 --body x'
expect 'own repo: a carrier in another repo is not written by a call without owner/repo' 1 \
  "$(grep -c '^- \[ \] ww3d/else#487 changed' <<<"$cc")"

finish
