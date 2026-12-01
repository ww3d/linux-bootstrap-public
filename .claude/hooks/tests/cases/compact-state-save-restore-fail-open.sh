#!/usr/bin/env bash
# Hook suite section: save-compact-state.sh / restore-compact-state.sh, fail-open and token masking
# Run alone: bash .claude/hooks/tests/cases/compact-state-save-restore-fail-open.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../compact-state-save-restore-setup.sh
. "$here/compact-state-save-restore-setup.sh"

# --- fail-open ---
use_csnojq
: > "$cs_gate/cs35-read-main-pr"; cs_save cs35 "$fix/compact-state-part.jsonl" >/dev/null 2>&1
out="$(cs_restore cs35 "$fix/compact-state.jsonl" "$csnojq" 2>&1)"; rc=$?
f="$(cs_rfile cs35)"
expect 'without jq: rc 0' 0 "$rc"
check_contains 'without jq: the hint says so' 'jq is missing' "$out"
expect 'without jq: still eight sections' "$cs_eight" "$(cs_heads "$f")"
check_line 'without jq: the saved rule list' '- .agents/rules/pr.md' "$(cat "$f" 2>/dev/null)"
present_file 'without jq: the lock stands' "$cs_gate/cs35-compact-lock"
# A marker or lock that cannot be written is said, to the session and to the maintainer (ww3d/playbook#764).
mkdir -p "$cs_gate/cs36-cut-pending" "$cs_gate/cs36-compact-lock"
out="$(cs_restore cs36 "$fix/compact-state.jsonl" 2>&1)"; rc=$?
msg="$(printf '%s' "$out" | grep '^{' | jq -r .systemMessage | tr -d '\r')"
rm -rf "$cs_gate/cs36-cut-pending" "$cs_gate/cs36-compact-lock"
expect 'marker and lock not writable: rc 0' 0 "$rc"
check_contains '  the message names the marker' 'not written: ' "$msg"
check_contains '  by its name' cs36-cut-pending "$msg"
expect '  once, though two writes failed' 1 "$(printf '%s' "$msg" | grep -o cs36-cut-pending | grep -c .)"
check_contains '  and the lock' cs36-compact-lock "$msg"
# The mark of the entries read that cannot be moved on is said too: the next restore counts them again.
mkdir -p "$cs_proj/.agent/state/ticks/cs38/unexamined.json.tmp"
out="$(cs_restore cs38 "$fix/compact-state.jsonl" 2>&1)"; rc=$?
rm -rf "$cs_proj/.agent/state/ticks/cs38/unexamined.json.tmp"
expect 'the mark not moved on: rc 0' 0 "$rc"
check_contains '  the message names it' 'not written: the mark of the entries read' "$out"
out="$(cs_restore cs6 "$fix/no-such-transcript.jsonl" 2>&1)"; rc=$?
expect 'missing transcript: rc 0' 0 "$rc"
check_contains 'missing transcript: the hint says so' 'the transcript was not found' "$out"
csjqfail="$fix/cs-jqfail"; mkdir -p "$csjqfail"
printf '#!/usr/bin/env bash\nexit 5\n' > "$csjqfail/jq"; chmod +x "$csjqfail/jq"
out="$(cs_restore cs19 "$fix/compact-state.jsonl" "$csjqfail:$PATH" 2>&1)"; rc=$?
expect 'jq failing: rc 0' 0 "$rc"
check_contains 'jq failing: the hint names the cause' 'jq could not read the transcript' "$out"
check_contains 'jq failing: the rule list is still there' 'Rule files to reread' "$(cat "$(cs_rfile cs19)" 2>/dev/null)"
out="$(printf 'not json at all' | TMPDIR="$cs_tmp" bash "$restore_cs" 2>&1)"; rc=$?
expect 'garbage payload: restore rc 0, no output' '0:' "$rc:$out"
js "$fix/compact-state.jsonl"
out="$(printf '{"session_id":"cs36","transcript_path":%s,"source":"compact"}\n' "$REPLY" \
  | TMPDIR="$fix/cs-not-a-dir" CLAUDE_PROJECT_DIR="$cs_proj" bash "$restore_cs" 2>&1)"; rc=$?
expect 'restore, no folder to write to: rc 0, no output' '0:' "$rc:$out"
out="$(restore_event cs37 "$fix/compact-state.jsonl" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="" "$BASH" "$restore_cs" 2>&1)"; rc=$?
expect 'no project root: rc 0, no output' '0:' "$rc:$out"
absent_file 'no project root: no lock' "$cs_gate/cs37-compact-lock"
# Without CLAUDE_PROJECT_DIR the payload's cwd names the project.
js "$fix/compact-state.jsonl"; t="$REPLY"; js "$cs_proj"
printf '{"session_id":"cs29","transcript_path":%s,"cwd":%s,"source":"compact"}\n' "$t" "$REPLY" \
  | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="" "$BASH" "$restore_cs" >/dev/null 2>&1
present_file 'the cwd names the project' "$(cs_rfile cs29)"
# A control character in an input keeps the output valid JSON.
cs_cf="$fix/compact-state-ctrl.jsonl"
{ printf '%s\n' '{"type":"user","message":{"role":"user","content":"Farbe \u001b[31mrot\u001b[0m und \u0007 Glocke Kranichzug."},"origin":{"kind":"human"}}'
  printf '%s\n' '{"type":"system","subtype":"compact_boundary"}'; } > "$cs_cf"
out="$(cs_restore cs16 "$cs_cf" 2>&1)"
if printf '%s' "$out" | jq -e . >/dev/null 2>&1; then ok 'control characters: the output is valid JSON' valid
else bad 'control characters: the output is valid JSON' invalid valid; fi
check_contains 'control characters: the input still in the file' 'Kranichzug' "$(cat "$(cs_rfile cs16)" 2>/dev/null)"
# Windows forms of the paths: a transcript path with escaped backslashes; the hint names the file in Windows form.
if command -v cygpath >/dev/null 2>&1; then
  js "$(cygpath -w "$fix/compact-state.jsonl")"
  out="$(printf '{"session_id":"cs13","transcript_path":%s,"source":"compact"}\n' "$REPLY" \
    | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$cs_proj" bash "$restore_cs" 2>/dev/null)"
  check_line 'windows: a backslash transcript path is read' '> Bitte pruefe Zebrafant und Quokkabaum genau.' "$(cat "$(cs_rfile cs13)" 2>/dev/null)"
  check_contains 'windows: the hint names the file in Windows form' "$(cygpath -w "$(cs_rfile cs13)")" \
    "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.additionalContext' 2>/dev/null)"
  if printf '%s' "$out" | jq -e . >/dev/null 2>&1; then ok 'windows: the output is valid JSON' valid
  else bad 'windows: the output is valid JSON' invalid valid; fi
else
  echo '  skip windows path forms: no cygpath here'
fi

# Every token shape is masked, in the save as in the restore.
cs_tokens=(ghp_ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 github_pat_ABCDEFGHIJKLMNOPQRSTUVWX_0123
  sk-ant-api03-abcdefghijklmnopqrstuvwxyz0123 sk-abcdefghijklmnopqrstuvwxyz0123 xoxb-1234567890-abcdefghij
  AKIAABCDEFGHIJKLMNOP glpat-abcdefghijklmnopqrstu 'Bearer abcdefghijklmnopqrstuvwxyz.0123')
cs_masked=('ghp_[masked]' 'github_pat_[masked]' 'sk-ant-[masked]' 'sk-[masked]' 'xoxb-[masked]'
  'AKIA[masked]' 'glpat-[masked]' 'Bearer [masked]')
cs_tf="$fix/compact-state-tokens.jsonl"
for t in "${cs_tokens[@]}"; do
  js "Token $t hier."; printf '{"type":"user","message":{"role":"user","content":%s},"origin":{"kind":"human"}}\n' "$REPLY"
done > "$cs_tf"
for t in "${cs_tokens[@]}"; do : > "$cs_gate/cs14-read-main-local-$t"; done
cs_save cs14 "$cs_tf" >/dev/null 2>&1
saved="$(cat "$cs_gate/cs14-compact-rules" 2>/dev/null)"
cs_restore cs14 "$cs_tf" >/dev/null 2>&1
body="$(cat "$(cs_rfile cs14)" 2>/dev/null)"; all="$(cat "$(cs_afile cs14)" 2>/dev/null)"
for i in "${!cs_tokens[@]}"; do
  t="${cs_tokens[$i]}"
  check_not_contains "mask: ${t:0:6}... not in the save" "${t: -8}" "$saved"
  check_not_contains "mask: ${t:0:6}... not in the restore file" "${t: -8}" "$body"
  check_line "mask: ${t:0:6}... masked in the restore file" "> Token ${cs_masked[$i]} hier." "$body"
  check_not_contains "mask: ${t:0:6}... not in the whole stand" "${t: -8}" "$all"
  check_line "mask: ${t:0:6}... masked in the whole stand" "> Token ${cs_masked[$i]} hier." "$all"
done

finish
