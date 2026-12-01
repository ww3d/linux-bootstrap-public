#!/usr/bin/env bash
# Hook suite section: restore-compact-state.sh against the carriers of the last save - what no carrier holds, the
# carriers another hand changed since checked (ww3d/playbook#487)
# Run alone: bash .claude/hooks/tests/cases/compact-state-restore-carriers.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../compact-state-restore-carriers-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../compact-state-restore-carriers-setup.sh"

echo "== restore-compact-state.sh: carriers of the last save, changed since checked (ww3d/playbook#487) =="
mcp_write() { # id, ISO time -> an own comment on ww3d/demo#7 through the GitHub MCP, call and result at that time
  TX_TS="$2" call "$1" mcp__github__add_issue_comment '{"owner":"ww3d","repo":"demo","issue_number":7,"body":"Stand"}'
  TX_TS="$2" result "$1" 'comment created'
}

# The history against the carrier: a carried sentence is no box, an uncarried promise is one.
tx="$fix/cr1.jsonl"; fresh
{
  said 'Gesichert.'
  human 'Bitte trage den Export Seidenreiher in den Traeger ein.'
  said 'Ich trage den Export Seidenreiher heute ein.'
  said 'Ich melde den Stand Kormoranflug am Abend.'
  for i in 1 2 3 4 5 6; do mcp_write "toolu_w$i" "2026-11-12T11:0$i:00.000Z"; done
} > "$tx"
cs_state "$proj" cr1 1 2026-11-12T1000Z 2026-11-12T10:00:00Z ww3d/demo#7
since ww3d_demo '[{"number":7,"title":"Export Seidenreiher","updated_at":"2026-11-12T11:06:00Z"}]'
comments ww3d_demo_7 '[{"created_at":"2026-11-12T11:01:00Z","updated_at":"2026-11-12T11:01:00Z"},
 {"created_at":"2026-11-12T11:02:00Z","updated_at":"2026-11-12T11:02:00Z"},
 {"created_at":"2026-11-12T11:03:00Z","updated_at":"2026-11-12T11:03:00Z"},
 {"created_at":"2026-11-12T11:04:00Z","updated_at":"2026-11-12T11:04:00Z"},
 {"created_at":"2026-11-12T11:05:00Z","updated_at":"2026-11-12T11:05:00Z"},
 {"created_at":"2026-11-12T11:06:00Z","updated_at":"2026-11-12T11:06:00Z"}]'
cr_run cr1 "$tx"
hist="$(cs_sect 'History without a carrier' "$f")"
check_not_contains 'history: a sentence the carrier holds is no box' 'Seidenreiher' "$hist"
check_contains 'history: a promise no carrier holds is a box' '- [ ] L4 2026-11-12T1004Z promise: Ich melde den Stand Kormoranflug am Abend.' "$hist"
cc="$(cs_sect 'Carriers changed since checked' "$f")"
check_contains 'changed: the section names checked and checkedAt' 'Since 2026-11-12T1000Z (checkedAt 2026-11-12T10:00:00Z)' "$cc"
check_line 'changed: six changes of own write calls give no box' '_no carrier changed by another hand_' "$cc"
calls_="$(cat "$forge/calls.log" 2>/dev/null)"
check_line 'changed: one forge call per repo since checkedAt' 'repos/ww3d/demo/issues?since=2026-11-12T10:00:00Z&state=all&per_page=100' "$calls_"
check_line 'changed: the comments of the changed carrier since checkedAt' 'repos/ww3d/demo/issues/7/comments?since=2026-11-12T10:00:00Z&per_page=100' "$calls_"
# The maintainer's yes as a comment on the carrier: one change of another hand, one box.
since ww3d_demo '[{"number":7,"title":"Export Seidenreiher","updated_at":"2026-11-12T11:30:00Z"}]'
comments ww3d_demo_7 '[{"created_at":"2026-11-12T11:01:00Z","updated_at":"2026-11-12T11:01:00Z"},
 {"created_at":"2026-11-12T11:02:00Z","updated_at":"2026-11-12T11:02:00Z"},
 {"created_at":"2026-11-12T11:03:00Z","updated_at":"2026-11-12T11:03:00Z"},
 {"created_at":"2026-11-12T11:04:00Z","updated_at":"2026-11-12T11:04:00Z"},
 {"created_at":"2026-11-12T11:05:00Z","updated_at":"2026-11-12T11:05:00Z"},
 {"created_at":"2026-11-12T11:06:00Z","updated_at":"2026-11-12T11:06:00Z"},
 {"created_at":"2026-11-12T11:30:00Z","updated_at":"2026-11-12T11:30:00Z"}]'
cr_run cr1 "$tx"
cc="$(cs_sect 'Carriers changed since checked' "$f")"
expect 'changed: one change of another hand among six own gives one box' 1 "$(grep -c '^- \[ \] ww3d/demo#7 changed' <<<"$cc")"
check_line "changed: the maintainer's yes elsewhere names carrier, title and time" \
  '- [ ] ww3d/demo#7 changed since 2026-11-12T10:00:00Z: Export Seidenreiher (changes at 2026-11-12T11:30:00Z)' "$cc"
# An own write through gh in Bash counts as own too.
tg="$fix/cr2.jsonl"; fresh
{
  said 'Gesichert.'
  TX_TS=2026-11-12T11:40:00.000Z call toolu_g1 Bash '{"command":"gh issue comment 7 --repo ww3d/demo --body Stand"}'
  TX_TS=2026-11-12T11:40:00.000Z result toolu_g1 'https://github.com/ww3d/demo/issues/7#issuecomment-1'
} > "$tg"
cs_state "$proj" cr2 1 2026-11-12T1000Z 2026-11-12T10:00:00Z ww3d/demo#7
since ww3d_demo '[{"number":7,"title":"Export Seidenreiher","updated_at":"2026-11-12T11:40:00Z"}]'
comments ww3d_demo_7 '[{"created_at":"2026-11-12T11:40:00Z","updated_at":"2026-11-12T11:40:00Z"}]'
cr_run cr2 "$tg"
check_line 'changed: an own gh write in Bash gives no box' '_no carrier changed by another hand_' \
  "$(cs_sect 'Carriers changed since checked' "$f")"
# A read through the MCP is no write: the change at its time stays another hand's.
cs_state "$proj" cr3 1 2026-11-12T1000Z 2026-11-12T10:00:00Z ww3d/demo#7
cr_run cr3 "$tr_"
expect 'changed: a read call at the same time is no own write' 1 "$(grep -c '^- \[ \] ww3d/demo#7 changed' <<<"$(cs_sect 'Carriers changed since checked' "$f")")"
# A change before checkedAt is no change.
since ww3d_demo '[{"number":7,"title":"Export Seidenreiher","updated_at":"2026-11-12T09:00:00Z"}]'
comments ww3d_demo_7 '[]'
cr_run cr3 "$tr_"
check_line 'changed: a change before checkedAt gives no box' '_no carrier changed by another hand_' "$(cs_sect 'Carriers changed since checked' "$f")"

# The forge call fails: the section says which repo was not checked and why.
body ww3d_broken_1 'Traeger ohne Abruf.'
cs_state "$proj" cr4 1 2026-11-12T1000Z 2026-11-12T10:00:00Z ww3d/broken#1
cr_run cr4 "$tr_"
check_contains 'forge failing: the repo is not checked, with the cause' 'carriers changed: not checked for ww3d/broken (HTTP 502: Bad Gateway' \
  "$(cs_sect 'Carriers changed since checked' "$f")"
expect 'forge failing: still eight sections' 8 "$(grep -c '^## ' "$f")"

# A check line "transcript: not readable" newer than checked leaves the stretch since it unchecked.
body ww3d_demo_8 '## Open points
checked: 2026-11-12T1100Z · transcript: not readable (Datei fehlt)'
cs_state "$proj" cr5 1 2026-11-12T1000Z 2026-11-12T10:00:00Z ww3d/demo#8
cr_run cr5 "$tx"
check_contains 'not readable: the history names the stretch unchecked' 'Unchecked since checked: 2026-11-12T1100Z' \
  "$(cs_sect 'History without a carrier' "$f")"
body ww3d_demo_8 '## Open points
checked: 2026-11-12T0900Z · transcript: not readable (Datei fehlt)'
cr_run cr5 "$tx"
check_not_contains 'not readable: an older check line leaves nothing unchecked' 'Unchecked since' "$(cs_sect 'History without a carrier' "$f")"

finish
