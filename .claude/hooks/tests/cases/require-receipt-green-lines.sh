#!/usr/bin/env bash
# Hook suite section: require-receipt.sh, every green line of a receipt against the read record
# Run alone: bash .claude/hooks/tests/cases/require-receipt-green-lines.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
use_receipt_proj
export CLAUDE_PROJECT_DIR="$receipt_proj"

echo "== require-receipt.sh: every green line against the read record (ww3d/playbook#366, C1) =="
c1_tmp="$fix/c1-tmp"; mkdir -p "$c1_tmp/claude-rule-gate"
c1() { # label, expected verdict, stop_hook_active, markers...
  # One session id per case: a repeated id would leave the earlier case's markers (an audit read) standing.
  # Each case ends in ok or bad, so pass + fail counts the finished ones: unique per case.
  local label="$1" want="$2" active="$3" sid="c1-$$-$((pass + fail))" payload out v m; shift 3
  for m in "$@"; do : > "$c1_tmp/claude-rule-gate/${sid}-${m}"; done
  # C1_SHORT: the line-reached file of a short read of the audit, "<reached> <end>".
  [ -z "${C1_SHORT:-}" ] || printf '%s\n' "$C1_SHORT" > "$c1_tmp/claude-rule-gate/${sid}-read-main-core.audit.2026-02-02T0000Z.short"
  # The hook ends silent on ALLOW and on a failed jq alike: input the hook cannot parse must not read as ALLOW.
  payload="$(stop_in "$fix/${C1_FIX:-c1-receipt}.jsonl" "$active" "$sid")"
  if ! printf '%s' "$payload" | jq -e . >/dev/null 2>&1; then bad "$label" "NOINPUT" "$want"; return; fi
  out="$(printf '%s' "$payload" | TMPDIR="$c1_tmp" bash "$stop" 2>&1)"
  c1_out="$out"
  if has_text '"decision":"block"' "$out"; then v=BLOCK
  elif has_text 'systemMessage' "$out"; then v=WARN
  elif [ -z "$out" ]; then v=ALLOW; else v="ERR $out"; fi
  if [ "$v" = "$want" ]; then ok "$label" "$v"; else bad "$label" "$v" "$want"; fi
}
c1 'all green lines recorded'               ALLOW false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z read-main-carrier
c1 'the audit line without its read'        WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
c1 'a rule line without its read'           WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z
c1 'a read of a sub-agent does not count'   WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z read-agent-1-carrier
c1 'no sign that the record runs: pass'     ALLOW false read-main-core.claude
c1 'second stop: no second warning, no block' ALLOW true  recorder.on
for v in longhead kern gedaechtnis; do
  C1_FIX="c1-$v" c1 "no receipt ('$v'): no line is checked" ALLOW false recorder.on read-main-core.claude
done
all_read="read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z read-main-carrier"
# shellcheck disable=SC2086 # the marker list splits on purpose
{
C1_FIX=c1-fullpath c1 'a rule line with its full path, unread'     WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z
C1_FIX=c1-fullpath c1 'a rule line with its full path, read'       ALLOW false recorder.on $all_read
C1_FIX=c1-other    c1 'a file that is no rule has no marker: pass' ALLOW false recorder.on $all_read
C1_FIX=c1-loose    c1 'tabs and a short checksum are still checked' WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z
C1_FIX=c1-auditdocs c1 'an audit note under docs/audit/, read'     ALLOW false recorder.on $all_read
C1_FIX=c1-auditdocs c1 'an audit note under docs/audit/, unread'   WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
C1_FIX=c1-auditbare c1 'an audit line without a note, none read'   WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
C1_FIX=c1-auditbare c1 'an audit line without a note, one read'    ALLOW false recorder.on $all_read
C1_FIX=c1-crlf     c1 'a receipt with CRLF line ends, unread'      WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z
C1_FIX=c1-echo     c1 'an echoed receipt: its green lines checked' WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z
C1_FIX=c1-echo     c1 'an echoed receipt, all read'                ALLOW false recorder.on $all_read
# ww3d/playbook#533: the audit name is pulled out of the brackets by pattern; one session id per case.
C1_FIX=c1-auditextra c1 'an audit note with text after the name, read'   ALLOW false recorder.on $all_read
C1_FIX=c1-auditextra c1 'an audit note with text after the name, unread'  WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
check_contains 'the reason names the audit file, no read recorded' 'Audit (no read of state-2026-02-02T0000Z.md recorded)' "$c1_out"
C1_FIX=c1-auditextra C1_SHORT='48 49' c1 'the same note after a short read' WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
check_contains 'the reason names the line reached and the end of the short form' 'Audit (read through line 48, short form ends at 49)' "$c1_out"
C1_FIX=c1-auditextra C1_SHORT='junk' c1 'an unreadable line-reached file' WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
check_contains 'the reason falls back to no read recorded' 'Audit (no read of state-2026-02-02T0000Z.md recorded)' "$c1_out"
C1_FIX=c1-auditpathextra c1 'an audit note with a path and text around it, read'   ALLOW false recorder.on $all_read
C1_FIX=c1-auditpathextra c1 'an audit note with a path and text around it, unread' WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
C1_FIX=c1-auditnoname    c1 'a bracket without an audit name, none read'  WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
check_contains 'the reason for a bracket without a name' 'Audit (no read of an audit recorded)' "$c1_out"
C1_FIX=c1-auditnoname    c1 'a bracket without an audit name, one read'   ALLOW false recorder.on $all_read
C1_FIX=c1-auditbare C1_SHORT='3 9' c1 'a line-reached file alone is no read of an audit' WARN false recorder.on read-main-core.agents read-main-core.claude read-main-carrier
check_contains 'the bare line names the short read' 'Audit (read through line 3, short form ends at 9)' "$c1_out"
for v in abs dot nospace indent after backslash; do
  C1_FIX="c1-$v" c1 "a rule line spelled '$v', unread" WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z
done
C1_FIX=c1-backslash c1 'an audit note with a backslash, read'      ALLOW false recorder.on $all_read
}
out="$(stop_in "$fix/c1-receipt.jsonl" | TMPDIR="$c1_tmp" bash "$stop" 2>&1)"
if [ -z "$out" ]; then ok 'no session id: pass' ALLOW; else bad 'no session id: pass' "$out" ALLOW; fi
crjq="$fix/crjq"; mkdir -p "$crjq"
printf '#!/usr/bin/env bash\n"%s" "$@" | sed "s/$/\\r/"\n' "$(command -v jq)" > "$crjq/jq"; chmod +x "$crjq/jq"
: > "$c1_tmp/claude-rule-gate/c1-cr-$$-recorder.on"
out="$(stop_in "$fix/c1-receipt.jsonl" true "c1-cr-$$" \
  | PATH="$crjq:$PATH" TMPDIR="$c1_tmp" bash "$stop" 2>&1)"
case "$out" in *'"decision":"block"'*) bad 'a jq with CRLF ends: the second stop repeats no warning' "$out" silent ;;
  '') ok 'a jq with CRLF ends: the second stop repeats no warning' silent ;;
  *) bad 'a jq with CRLF ends: the second stop repeats no warning' "$out" silent ;; esac
: > "$c1_tmp/claude-rule-gate/c1-n-$$-recorder.on"
out="$(stop_in "$fix/c1-receipt.jsonl" false "c1-n-$$" \
  | TMPDIR="$c1_tmp" bash "$stop" 2>&1)"
if has_text 'AGENTS.md, CLAUDE.md, Audit (no read of state-2026-02-02T0000Z.md recorded), carrier.md' "$out"; then ok 'the reason names each unread file' found
else bad 'the reason names each unread file' "$out" 'AGENTS.md, CLAUDE.md, Audit (no read of state-2026-02-02T0000Z.md recorded), carrier.md'; fi

echo "== require-receipt.sh: a single broken line never voids the whole transcript =="
# A line cut mid-write sits before the receipt: it is skipped, and the receipt after it is still
# checked against the read record (jq -R + fromjson? per line, not one -s slurp that fails whole).
{ printf '{"type":"assistant","message":{"role":"assistant","content":[{"type":"te\n'; cat "$fix/c1-receipt.jsonl"; } > "$fix/c1-broken.jsonl"
C1_FIX=c1-broken c1 'a broken line before the receipt: its unread line still warns' WARN false recorder.on read-main-core.agents read-main-core.claude read-main-core.audit.2026-02-02T0000Z
# shellcheck disable=SC2086 # the marker list splits on purpose
C1_FIX=c1-broken c1 'a broken line before the receipt: all read passes'               ALLOW false recorder.on $all_read

# A receipt before a compaction is stale: its green lines are not checked against the reads the
# compaction ended.
{ cat "$fix/c1-receipt.jsonl"; printf '{"type":"system","subtype":"compact_boundary"}\n'; } > "$fix/c1-stale.jsonl"
C1_FIX=c1-stale c1 'a receipt before a compaction is not checked' ALLOW false recorder.on read-main-core.agents read-main-core.claude


finish
