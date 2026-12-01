#!/usr/bin/env bash
# Hook suite section: require-rule-read.sh, the restore gate of /controller-mode (ww3d/playbook#750) - a lone restore
# with a quoted reason, nothing chained outside the quotes, and no second lock once the session holds a restore.
# Run alone: bash .claude/hooks/tests/cases/require-rule-read-restore-gate.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"

rg="$fix/restore-gate"; rg_gate="$rg/tmp/claude-rule-gate"; rg_proj="$rg/proj"
mkdir -p "$rg/tmp" "$rg_proj/.agent/state"
rg_out() { # session, tool, tool_input json -> the gate's output
  printf '{"session_id":"%s","transcript_path":"%s","cwd":"/tmp","hook_event_name":"PreToolUse","tool_name":"%s","tool_input":%s}' \
    "$1" "$rg/none.jsonl" "$2" "$3" | TMPDIR="$rg/tmp" CLAUDE_PROJECT_DIR="$rg_proj" bash "$ruleread" 2>&1
}
rg_typed() { # session -> the output of a typed /controller-mode
  printf '{"session_id":"%s","hook_event_name":"UserPromptExpansion","command_name":"controller-mode"}' "$1" \
    | TMPDIR="$rg/tmp" CLAUDE_PROJECT_DIR="$rg_proj" bash "$ruleread" 2>&1
}
rg_locked() { # tool, command -> LOCK or PASS for session r1, which owes its restore
  js "$2"
  case "$(rg_out r1 "$1" "{\"command\":$REPLY}")" in *'reads its predecessor first'*) printf LOCK ;; *) printf PASS ;; esac
}

echo "== restore gate: a reason in quotes may hold ; & | < >, outside the quotes nothing passes (ww3d/playbook#750) =="
rg_out r1 Skill '{"skill":"controller-mode"}' > /dev/null
present_file 'the Skill call /controller-mode leaves the marker' "$rg_gate/r1-restore-owed"
ss='bash .claude/hooks/session-state.sh restore'
expect 'a reason with ; in double quotes passes'          PASS "$(rg_locked Bash "$ss --none \"a; b\"")"
expect 'a reason with & | < > in double quotes passes'    PASS "$(rg_locked Bash "$ss --none \"a & b | c < d > e\"")"
expect 'a pipe inside single quotes passes'               PASS "$(rg_locked Bash "$ss --none 'a | b'")"
expect 'a reason with " and $( inside single quotes passes' PASS "$(rg_locked Bash "$ss --none 'sagt \"x\" \$(y)'")"
expect 'options around the reason pass'                   PASS "$(rg_locked Bash "$ss --session r1 --none \"a; b\" --quiet")"
expect 'restore --from with its words passes'             PASS "$(rg_locked Bash "$ss --from o/r#1 --predecessor ctrl-pb-59")"
expect 'a quoted path with a space passes'                PASS "$(rg_locked Bash "bash \"D:/a b/.claude/hooks/session-state.sh\" restore --none \"a; b\"")"
expect 'PowerShell: a Windows path passes'                PASS "$(rg_locked PowerShell "bash .claude\\hooks\\session-state.sh restore --none \"a; b\"")"
expect '--none x; rm y is refused'                        LOCK "$(rg_locked Bash "$ss --none x; rm y")"
expect 'a command after the closing quote is refused'     LOCK "$(rg_locked Bash "$ss --none \"a; b\" && rm y")"
expect '$( inside double quotes is refused'               LOCK "$(rg_locked Bash "$ss --none \"a \$(rm y)\"")"
expect 'a backtick inside double quotes is refused'       LOCK "$(rg_locked Bash "$ss --none \"a \`rm y\`\"")"
expect 'an escaped quote opening no string is refused'    LOCK "$(rg_locked Bash "$ss --none \\\"; rm y; echo \\\"")"
expect 'an escaped quote inside double quotes is refused' LOCK "$(rg_locked Bash "$ss --none \"a\\\" \"; rm y; echo \"")"
expect "\$'...' quoting is refused"                       LOCK "$(rg_locked Bash "$ss --none \$'x\\' ' ; rm y ; ''")"
expect 'a second quoted reason is refused'                LOCK "$(rg_locked Bash "$ss --none \"a\" \"b\"")"
expect 'an unclosed quote is refused'                     LOCK "$(rg_locked Bash "$ss --none \"a; rm y")"
expect 'a new line outside the quotes is refused'         LOCK "$(rg_locked Bash "$ss --none x"$'\n'"rm y")"
expect 'a command that only names the restore is refused' LOCK "$(rg_locked Bash "rm -rf y session-state.sh restore")"
expect 'a typographic quote inside single quotes passes'  PASS "$(rg_locked Bash "$ss --none 'a’ ; rm y ; ’'")"
expect 'PowerShell: a typographic quote is refused'       LOCK "$(rg_locked PowerShell "$ss --none 'a’ ; rm y ; ’'")"
expect 'PowerShell: a new line outside the quotes is refused' LOCK "$(rg_locked PowerShell "$ss --none x"$'\n'"Remove-Item y")"
# The carriage return as the JSON escape backslash-r, written into the payload directly.
expect 'PowerShell: a carriage return outside the quotes is refused' LOCK "$(case "$(rg_out r1 PowerShell \
  "{\"command\":\"$ss --none x\rRemove-Item y\"}")" in *'reads its predecessor first'*) printf LOCK ;; *) printf PASS ;; esac)"
check_contains 'the refusal names the quoted reason' 'restore --none \"<reason>\"' "$(rg_out r1 Bash '{"command":"ls"}')"

echo "== restore gate: a session that holds a restore owes none again (ww3d/playbook#750) =="
printf 'x' > "$rg_gate/r2-restored"
rg_out r2 Skill '{"skill":"controller-mode"}' > /dev/null
absent_file 'Skill call with -restored: no marker'         "$rg_gate/r2-restore-owed"
printf 'predecessor=p\n' > "$rg_proj/.agent/state/r3-succession.done"
rg_out r3 Skill '{"skill":"anthropic-skills:controller-mode"}' > /dev/null
absent_file 'Skill call with succession.done: no marker'   "$rg_gate/r3-restore-owed"
expect 'after it a call passes' PASS "$(case "$(rg_out r3 Bash '{"command":"gh pr list"}')" in *'reads its predecessor first'*) printf LOCK ;; *) printf PASS ;; esac)"
printf 'x' > "$rg_gate/r4-restored"
expect 'typed with -restored: no hint' '' "$(rg_typed r4)"
absent_file 'typed with -restored: no marker'              "$rg_gate/r4-restore-owed"
printf 'predecessor=p\n' > "$rg_proj/.agent/state/r5-succession.done"
rg_typed r5 > /dev/null
absent_file 'typed with succession.done: no marker'        "$rg_gate/r5-restore-owed"
rg_out r6 Skill '{"skill":"controller-mode"}' > /dev/null
present_file 'Skill call without either: the marker stands' "$rg_gate/r6-restore-owed"
check_contains 'typed without either: the hint'            'Restore gate' "$(rg_typed r7)"
present_file 'typed without either: the marker stands'     "$rg_gate/r7-restore-owed"

finish
