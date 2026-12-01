#!/usr/bin/env bash
# Hook suite section: restore-compact-state.sh, the rule files to reread after a compaction
# Run alone: bash .claude/hooks/tests/cases/compact-state-save-restore-rules.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../compact-state-save-restore-setup.sh
. "$here/compact-state-save-restore-setup.sh"

# Whole lines equal to the first argument in the text of the second, without a process.
cs_cnt() { # line, text -> the number
  local n=0 l
  while IFS= read -r l || [ -n "$l" ]; do [ "$l" = "$1" ] && n=$((n + 1)); done <<<"$2"
  echo "$n"
}
# --- the rule files to reread ---
# Only files there in the project: AGENTS.md and code.md read before stay off a project without them.
cs_save cs11 "$fix/compact-state-part.jsonl" >/dev/null 2>&1
cs_restore cs11 "$fix/compact-state.jsonl" >/dev/null 2>&1
check_contains 'rules: a save without rule reads is not a missing save' '_none: no rule file was read' "$(cat "$(cs_rfile cs11)" 2>/dev/null)"
cs_restore cs28 "$fix/compact-state.jsonl" >/dev/null 2>&1
check_contains 'rules: no save is said' '_no save found' "$(cat "$(cs_rfile cs28)" 2>/dev/null)"
: > "$cs_gate/cs27-read-main-chat"; : > "$cs_gate/cs27-read-main-local-naming"; : > "$cs_gate/cs27-read-main-core.agents"
cs_save cs27 "$fix/compact-state-part.jsonl" >/dev/null 2>&1
cs_restore cs27 "$fix/compact-state.jsonl" >/dev/null 2>&1
body="$(cat "$(cs_rfile cs27)" 2>/dev/null)"
expect 'rules: a file read before is listed once' 1 "$(cs_cnt '- .agents/rules/chat.md' "$body")"
check_line 'rules: the local rule read before is listed' '- .agents/rules/local/naming.md' "$body"
check_not_contains 'rules: the unread local rule is not listed' 'local/ci-silence.md' "$body"
check_not_contains 'rules: a read file missing in the project is not listed' 'AGENTS.md' "$body"
# Ten rule files read before the compaction are listed once; the next compaction without new reads
# asks for none again.
r10="$fix/cs-r10"; mkdir -p "$r10/.agents/rules"
for i in 1 2 3 4 5 6 7 8 9 10; do : > "$r10/.agents/rules/r$i.md"; : > "$cs_gate/cs9-read-main-r$i"; done
cs_save cs9 "$fix/compact-state-part.jsonl" >/dev/null 2>&1
cs_restore cs9 "$fix/compact-state.jsonl" "$PATH" "$r10" >/dev/null 2>&1
expect 'ten rule files: each listed once' 10 "$(grep -c '^- \.agents/rules/r[0-9]*\.md$' "$(cs_rfile cs9 "$r10")" 2>/dev/null)"
printf '%s\n' '{"session_id":"cs9","hook_event_name":"SessionStart","source":"compact"}' \
  | CLAUDE_PROJECT_DIR="$r10" TMPDIR="$cs_tmp" bash "$readconfirm" >/dev/null 2>&1
cs_save cs9 "$fix/compact-state-part.jsonl" >/dev/null 2>&1
cs_restore cs9 "$fix/compact-state.jsonl" "$PATH" "$r10" >/dev/null 2>&1
check_contains 'ten rule files: the next compaction asks for none again' '_none: no rule file was read' "$(cat "$(cs_rfile cs9 "$r10")" 2>/dev/null)"
expect 'ten rule files: the lock still needs only the restore file' 1 "$(grep -c '^need=' "$cs_gate/cs9-compact-lock" 2>/dev/null)"

finish
