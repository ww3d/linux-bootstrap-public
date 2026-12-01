#!/usr/bin/env bash
#
# The shared library of the hook suite: paths, verdict helpers and the event builders every section file
# under cases/ uses. A section file sources it first and calls `finish` last.
#
# Fixtures: run-tests.sh builds them once per run and hands their folder over in HOOK_TESTS_FIX; each
# section copies them into its own folder (HOOK_TESTS_OWN), so whatever a section writes stays its own
# and no section reads what another wrote. A section file started alone builds its own fixtures.
#
# Exit and result: `finish` prints the section's count and the line `HOOK-TESTS-RESULT <ok> <failed>`,
# which run-tests.sh reads; a section that ends without that line is red there.
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck disable=SC2034 # the variables below are read by the section files that source this one
set -uo pipefail
# The suite may itself run in a background session (`claude --bg` sets CLAUDE_JOB_DIR): the hooks would then
# take their background path everywhere. Cleared here; the cases for that path set it themselves.
unset CLAUDE_JOB_DIR
# block-announce-end.sh wakes late only in an interactive terminal session (ww3d/playbook#515):
# the cases that need it set the run kind themselves.
unset CLAUDE_CODE_ENTRYPOINT CLAUDE_CODE_REMOTE ANNOUNCE_REWAKE_SECONDS ANNOUNCE_REWAKE_POLL
# Git Bash's path switches from the caller (ww3d/playbook#507) would keep the native jq and git from opening the
# suite's /d/... and /tmp paths. Cleared here; the case for a hook that inherits them sets them itself.
unset MSYS_NO_PATHCONV MSYS2_ARG_CONV_EXCL
# guard-kill.sh lets an ending of the session's own process pass (ww3d/playbook#511); a suite run inside a session
# would then pass `kill <its child>`. `none` keeps the walk off; the block for the walk sets its own root.
export GUARD_KILL_ROOT_PID=none
# The hooks place a missing copy of pb-hook beside the checked-in programs; a suite run writes none into the
# checkout. cases/pb-copy.sh names its own folder.
export PLAYBOOK_PB_BIN=/dev/null
# The further channel, the session kind and the cut clock of the machine running the suite (ww3d/playbook#650): every
# case that needs one sets PLAYBOOK_CARRIER_TEXT_CMD, PLAYBOOK_SESSION_KIND or PLAYBOOK_CUT_CLOCK itself, every
# "without" case would otherwise inherit it. Cleared here, so a section reads the same in every environment.
unset PLAYBOOK_CARRIER_TEXT_CMD PLAYBOOK_SESSION_KIND PLAYBOOK_CUT_CLOCK
# The rc session the seat of a list entry is asked for (ww3d/playbook#750): only the cases of the seat set one.
unset RC_SESSION TICKS_SEAT_DEADLINE
# ticks.sh counts its three per process of the agent host's call (ww3d/playbook#750): the cases name the call in a
# transcript, the cases of the process set CLAUDE_PID themselves.
unset CLAUDE_PID

here="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# cases/pre-tool-parity.sh puts a copy with recording guards in the hooks folder's place.
hooks="${HOOK_TESTS_HOOKS:-$(cd "$here/.." && pwd)}"
repo_root="$(cd "$here/../../.." && pwd)"
stop="$hooks/require-receipt.sh"
ruleread="$hooks/require-rule-read.sh"
readconfirm="$hooks/read-confirm.sh"
guard="$hooks/guard-kill.sh"
recorder="$hooks/record-rule-read.sh"
announce="$hooks/block-announce-end.sh"
save_cs="$hooks/save-compact-state.sh"
restore_cs="$hooks/restore-compact-state.sh"

if [ -n "${HOOK_TESTS_FIX:-}" ] && [ -n "${HOOK_TESTS_OWN:-}" ]; then
  fix="$HOOK_TESTS_OWN"
  if ! { mkdir -p "$fix" && cp -R "$HOOK_TESTS_FIX/." "$fix/"; }; then echo "cannot copy the fixtures to $fix" >&2; exit 2; fi
else
  # Started alone: one run folder under the repo's artifacts/tmp/test (run-folder.sh), fixtures built here.
  # shellcheck source=SCRIPTDIR/run-folder.sh
  . "$here/run-folder.sh"
  open_run_folder "$repo_root"
  fix="$RUN_DIR"
  trap 'rm -rf "$fix"' EXIT
  bash "$here/mkfixtures.sh" "$fix" >/dev/null || { echo "mkfixtures.sh failed" >&2; exit 2; }
fi

pass=0; fail=0
ok() { pass=$((pass + 1)); printf '  ok   %-52s %s\n' "$1" "$2"; }
bad() { fail=$((fail + 1)); printf '  FAIL %-52s %s (expected %s)\n' "$1" "$2" "$3"; }
expect() { if [ "$3" = "$2" ]; then ok "$1" "$3"; else bad "$1" "$3" "$2"; fi; } # label, expected, got
# The section's count, then the line run-tests.sh adds up; exit 1 on any failed case.
finish() {
  echo
  printf '%s ok, %s failed\n' "$pass" "$fail"
  printf 'HOOK-TESTS-RESULT %s %s\n' "$pass" "$fail"
  [ "$fail" -eq 0 ]
}

# No network in the tests: the version lookup points at a repository that does not exist; an empty managed
# directory, so the machine's own policy never decides a case.
export READ_CONFIRM_REMOTE="$fix/no-such-remote"
mkdir -p "$fix/rc-managed-empty"
export READ_CONFIRM_MANAGED_DIR="$fix/rc-managed-empty"

# Stand-ins: a section shadows jq or grep in $stub to count or break their calls.
stub="$fix/stub"; mkdir -p "$stub"
real_jq="$(command -v jq)"
real_grep="$(command -v grep)"
calls="$fix/calls.log"

# Hook inputs are built here without a process (json.sh). A tool_input or other JSON argument is passed
# through as given and has to be compact JSON, as jq would print it.
# shellcheck source=SCRIPTDIR/json.sh
. "$here/json.sh"

# The permissionDecision of a hook output as `jq -r '.hookSpecificOutput.permissionDecision // "ERR"'` reads it,
# spaces around the colon included; ERR where the output is no object or names none. cases/harness-parity.sh
# holds it against jq.
decision_of() { # hook output -> REPLY
  local re='"permissionDecision"[[:space:]]*:[[:space:]]*"([a-z]*)"' t="${1#"${1%%[![:space:]]*}"}"
  if [[ $t == '{'* && $t =~ $re ]]; then REPLY="${BASH_REMATCH[1]}"; else REPLY=ERR; fi
}

# require-rule-read.sh: one PreToolUse event and its verdict.
rule_event() { # transcript, tool, command, session
  local t n s c
  js "$1"; t="$REPLY"; js "$2"; n="$REPLY"; js "$4"; s="$REPLY"
  if [ -z "$3" ]; then c='{}'; else js "$3"; c="{\"command\":$REPLY}"; fi
  printf '{"session_id":%s,"transcript_path":%s,"cwd":"/tmp","hook_event_name":"PreToolUse","tool_name":%s,"tool_input":%s}' \
    "$s" "$t" "$n" "$c"
}
# Its own TMPDIR: the hook keeps per-session markers there (stage 2, found
# receipts), and a marker left by an earlier run of this suite must not decide
# a case of this one.
gate_tmp="$fix/gate-tmp"; mkdir -p "$gate_tmp"
rule_verdict() { # event json [project dir]
  local out rc
  out="$(printf '%s' "$1" | TMPDIR="$gate_tmp" CLAUDE_PROJECT_DIR="${2:-$repo_root}" bash "$ruleread" 2>&1)"; rc=$?
  decision_of "$out"
  if [ "$REPLY" = deny ]; then printf 'DENY'
  elif [ -z "$out" ] && [ "$rc" = 0 ]; then printf 'ALLOW'
  else printf 'ERR(rc=%s)' "$rc"; fi
}
# Every call runs in a $(...) subshell, so a counter incremented here never
# reached the caller and every case shared one session id - harmless while the
# hook kept no per-session state that could turn a later DENY into an ALLOW,
# wrong since it remembers found receipts. The subshell's own PID is unique.
next_sid() { printf 'probe-rule-%s-%s' "$BASHPID" "$RANDOM"; }
chk_rule() { # label, expected, transcript, tool, command
  local v; v="$(rule_verdict "$(rule_event "$3" "$4" "$5" "$(next_sid)")")"
  if [ "$v" = "$2" ]; then ok "$1" "$v"; else bad "$1" "$v" "$2"; fi
}
rc_sid="probe-compact-$$"
rc_event() { local s; js "$rc_sid"; s="$REPLY"; js "$1"; printf '{"session_id":%s,"hook_event_name":"SessionStart","source":%s}' "$s" "$REPLY"; }
tool_event() { # transcript, tool, tool_input json, session
  local t n
  js "$1"; t="$REPLY"; js "$2"; n="$REPLY"; js "$4"
  printf '{"session_id":%s,"transcript_path":%s,"cwd":"/tmp","hook_event_name":"PreToolUse","tool_name":%s,"tool_input":%s}' \
    "$REPLY" "$t" "$n" "$3"
}
chk_tool() { # label, expected, tool, tool_input json [project dir]
  local v; v="$(rule_verdict "$(tool_event "$fix/rule-no-receipt.jsonl" "$3" "$4" "$(next_sid)")" "${5:-}")"
  if [ "$v" = "$2" ]; then ok "$1" "$v"; else bad "$1" "$v" "$2"; fi
}
nr="$fix/rule-no-receipt.jsonl"

# Verdicts by shell match, the meaning `grep -F` / `grep -xF` gave them: a needle of several lines matches
# where any one of its lines does.
has_text() { # needle, haystack; a needle of several lines matches when any non-empty line does
  local l
  case "$1" in *$'\n'*) while IFS= read -r l; do [ -n "$l" ] && [[ $2 == *"$l"* ]] && return 0; done <<<"$1"; return 1 ;; esac
  [[ $2 == *"$1"* ]]
}
has_line() { # whole line, haystack; a CR before the line end does not count (jq on Windows writes CRLF)
  local l h="${2//$'\r\n'/$'\n'}"
  case "$1" in *$'\n'*) while IFS= read -r l; do [ -n "$l" ] && has_line "$l" "$h" && return 0; done <<<"$1"; return 1 ;; esac
  h="${h%$'\r'}"
  [[ $'\n'$h$'\n' == *$'\n'"$1"$'\n'* ]]
}
check_contains() { # label, needle, haystack
  if has_text "$2" "$3"; then ok "$1" "found"
  else bad "$1" "not found: $2" "found"; fi
}
check_line() { # label, whole line, haystack
  if has_line "$2" "$3"; then ok "$1" "found"
  else bad "$1" "no line: $2" "found"; fi
}
check_not_contains() { # label, needle, haystack
  if has_text "$2" "$3"; then bad "$1" "found: $2" "not found"
  else ok "$1" "not found"; fi
}

# A file or folder this user cannot read (ww3d/playbook#764): chmod under Linux, a deny entry under Windows, where
# Git Bash's -r and chmod do not stop an open. 1 where it can be read all the same (root under Linux): the caller skips.
lock_read() { # path
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*) MSYS2_ARG_CONV_EXCL='*' icacls "$(cygpath -w "$1")" /deny "${USERNAME:-$USER}:(R)" > /dev/null 2>&1 ;;
    *) chmod 000 "$1" ;;
  esac
  if [ -d "$1" ]; then ! ls -A "$1" > /dev/null 2>&1; else ! { : < "$1"; } 2>/dev/null; fi
}
unlock_read() { # path
  case "$(uname -s 2>/dev/null)" in
    MINGW*|MSYS*|CYGWIN*) MSYS2_ARG_CONV_EXCL='*' icacls "$(cygpath -w "$1")" /remove:d "${USERNAME:-$USER}" > /dev/null 2>&1 ;;
    *) if [ -d "$1" ]; then chmod 755 "$1"; else chmod 644 "$1"; fi ;;
  esac
}

present_file() { if [ -e "$2" ]; then ok "$1" kept; else bad "$1" removed kept; fi; }
absent_file() { if [ -e "$2" ]; then bad "$1" kept removed; else ok "$1" removed; fi; }

# A project of its own for read-confirm.sh, built where a section needs it.
use_rc_root() {
rc_root="$fix/rc-root"
mkdir -p "$rc_root/.claude/skills/beispiel-skill" "$rc_root/.claude/skills/zweiter-skill" \
         "$rc_root/.agents/rules"
# Its own repository: the hook hashes against the nearest repository, and a root inside the
# checkout would resolve its paths against the checkout.
git init -q "$rc_root"
printf '# Test Project\n' > "$rc_root/CLAUDE.md"
printf '# Agents\n' > "$rc_root/AGENTS.md"
printf '1.0.0\n' > "$rc_root/VERSION"
printf -- '---\nname: beispiel-skill\n---\n# Beispiel\n' > "$rc_root/.claude/skills/beispiel-skill/SKILL.md"
printf -- '---\nname: zweiter-skill\n---\n# Zweiter\n' > "$rc_root/.claude/skills/zweiter-skill/SKILL.md"
cat > "$rc_root/.agents/rules/index.json" <<'EOF'
{
  "rules": [
    {
      "trigger": "code",
      "path": ".agents/rules/code.md"
    },
    {
      "trigger": "docs",
      "path": ".agents/rules/docs.md"
    }
  ]
}
EOF

rc_tmp="$fix/rc-tmp"; mkdir -p "$rc_tmp"
rc_config="$fix/rc-config-empty"; mkdir -p "$rc_config"
# An empty managed directory, so the machine's own policy never decides a case.
rc_managed="$fix/rc-managed-empty"; mkdir -p "$rc_managed"
export READ_CONFIRM_MANAGED_DIR="$rc_managed"
# No network in the tests: the version lookup points at a repository that does not exist.
export READ_CONFIRM_REMOTE="$fix/no-such-remote"
}
run_readconfirm_json() {
  CLAUDE_PROJECT_DIR="$rc_root" TMPDIR="$rc_tmp" CLAUDE_CONFIG_DIR="$rc_config" bash "$readconfirm"
}
run_readconfirm() { run_readconfirm_json | jq -r '.systemMessage'; }
version_ctx() { # remote, [version file content], [source], [TMPDIR]
  printf '%s\n' "${2:-1.0.0}" > "$rc_root/VERSION"
  printf '{"session_id":"v","source":"%s"}' "${3:-startup}" \
    | CLAUDE_PROJECT_DIR="$rc_root" TMPDIR="${4:-$rc_tmp}" CLAUDE_CONFIG_DIR="$rc_config" READ_CONFIRM_REMOTE="$1" bash "$readconfirm" \
    | jq -r '.systemMessage'
}

# record-rule-read.sh: a PostToolUse Read and its recording.
read_event() { # session, file_path, [agent_id], [tool_input extra json], [tool_response file json]
  # The extra fields and the span are compact JSON objects without file_path / filePath of their own.
  local s p a="" x="${4:-}" r="${5:-}"
  js "$1"; s="$REPLY"; js "$2"; p="$REPLY"
  [ -z "${3:-}" ] || { js "$3"; a=",\"agent_id\":$REPLY,\"agent_type\":\"general-purpose\""; }
  [ -n "$x" ] && [ "$x" != '{}' ] && x=",${x#\{}" || x='}'
  [ -n "$r" ] || r='{"startLine":1,"numLines":10,"totalLines":10}'
  [ "$r" = '{}' ] && r='{' || r="${r%\}},"
  printf '{"session_id":%s,"transcript_path":"/tmp/none.jsonl","cwd":"/nonexistent","hook_event_name":"PostToolUse","tool_name":"Read","tool_input":{"file_path":%s%s,"tool_response":{"type":"text","file":%s"filePath":%s}}%s}' \
    "$s" "$p" "$x" "$r" "$p" "$a"
}
record() { printf '%s' "$1" | TMPDIR="$gate_tmp" CLAUDE_PROJECT_DIR="$repo_root" bash "$recorder"; }

# guard-kill.sh: one command and its verdict.
kill_event() { local t; js "$1"; t="$REPLY"; js "$2"; printf '{"session_id":"k","hook_event_name":"PreToolUse","tool_name":%s,"tool_input":{"command":%s}}' "$t" "$REPLY"; }
kill_out() { kill_event "$1" "$2" | bash "$guard" 2>&1; }
chk_kill() { # label, expected (deny|allow), tool, command [reason fragment]
  local out got
  out="$(kill_out "$3" "$4")"
  if [ -z "$out" ]; then got=allow; else decision_of "$out"; got="$REPLY"; fi
  if [ "$got" = "$2" ]; then ok "$1" "$got"; else bad "$1" "$got" "$2"; fi
  if [ -n "${5:-}" ]; then check_contains "$1: reason" "$5" "$out"; fi
}

# require-receipt.sh reads its project's open tick lists and state: a project in the section's own folder, holding the
# rule files a receipt line is mapped to, so the state of the checkout decides no case (ww3d/playbook#750).
use_receipt_proj() { # -> global receipt_proj
  receipt_proj="$fix/receipt-proj"; mkdir -p "$receipt_proj/.agents"; cp -R "$repo_root/.agents/rules" "$receipt_proj/.agents/"
}

# save-compact-state.sh / restore-compact-state.sh and the lock after a compaction.
cs_tmp="$fix/cs-tmp"; cs_gate="$cs_tmp/claude-rule-gate"; mkdir -p "$cs_gate"
save_event() { # session, transcript, [cwd, default the repo root] -> a PreCompact payload
  local s t
  js "$1"; s="$REPLY"; js "$2"; t="$REPLY"; js "${3:-$repo_root}"
  printf '{"session_id":%s,"transcript_path":%s,"cwd":%s,"hook_event_name":"PreCompact","trigger":"auto"}' "$s" "$t" "$REPLY"
}
restore_event() { # session, transcript, [model] -> the SessionStart payload after a compaction
  local s m=""
  js "$1"; s="$REPLY"
  [ -z "${3:-}" ] || { js "$3"; m=",\"model\":$REPLY"; }
  js "$2"
  printf '{"session_id":%s,"transcript_path":%s,"hook_event_name":"SessionStart","source":"compact"%s}' "$s" "$REPLY" "$m"
}
cs_save() { # session, transcript
  save_event "$1" "$2" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$repo_root" bash "$save_cs"
}
# The restore writes into the project (.agent/state/), so every call names a project inside the test folder.
cs_restore() { # session, transcript, [PATH], [project root, default $cs_proj], [model of the payload]
  restore_event "$1" "$2" "${5:-}" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="${4:-$cs_proj}" PATH="${3:-$PATH}" "$BASH" "$restore_cs"
}
# session, [project root] -> the restore file
cs_rfile() { printf '%s/.agent/state/%s-restore.md' "${2:-$cs_proj}" "$1"; }
# session, [project root] -> the whole stand beside it (restore-all.md): the eight sections, every entry verbatim
cs_afile() { printf '%s/.agent/state/%s-restore-all.md' "${2:-$cs_proj}" "$1"; }
# session, [project root] -> the session's open entries with a duty (ticks.sh count), the number the hint names
cs_count() { (CLAUDE_PROJECT_DIR="${2:-$cs_proj}" bash "$hooks/ticks.sh" count --session "$1" < /dev/null 2>/dev/null); }

# Transcript lines for session-state.sh save and the restore, one per call; uuid and line count go up together.
# The time is 2026-11-12T10:<line % 60>:00Z unless TX_TS names it; TX_UUID_GROUP replaces the uuid's second group.
tx_n=0
fresh() { tx_n=0; } # a new transcript starts at line 1
line() { # json without uuid and timestamp -> one line with both
  local ts
  tx_n=$((tx_n + 1))
  printf -v ts '2026-11-12T10:%02d:00.000Z' "$((tx_n % 60))"
  printf '{"uuid":"%08d-%s-4bbb-8ccc-dddddddddddd","timestamp":"%s",%s}\n' "$tx_n" "${TX_UUID_GROUP:-aaaa}" "${TX_TS:-$ts}" "$1"
}
human() { js "$1"; line "\"type\":\"user\",\"origin\":{\"kind\":\"human\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"; }
said() { js "$1"; line "\"type\":\"assistant\",\"message\":{\"role\":\"assistant\",\"model\":\"${TX_MODEL:-claude-opus-5-5}\",\"content\":[{\"type\":\"text\",\"text\":$REPLY}]}"; }
peer() { # name, body
  local n b; js "$1"; n="$REPLY"; js "$2"; b="$REPLY"
  js "Another Claude session sent a message: $2"
  line "\"type\":\"user\",\"isMeta\":true,\"origin\":{\"kind\":\"peer\",\"from\":\"unknown\",\"name\":$n,\"body\":$b},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
}
ticks_ids="$(printf 'K%s ' {1..300})"
ticks_tx_call() { # tool_use id, transcript -> appends a running Bash call whose command closes any box
  printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"%s","name":"Bash","input":{"command":"ticks.sh close %s"}}]}}
' "$1" "$ticks_ids" >> "$2"
}
call() { # id, tool name, input json -> the assistant line of a tool call
  line "\"type\":\"assistant\",\"message\":{\"role\":\"assistant\",\"model\":\"${TX_MODEL:-claude-opus-5-5}\",\"content\":[{\"type\":\"tool_use\",\"id\":\"$1\",\"name\":\"$2\",\"input\":$3}]}"
}
result() { # id, text -> the user line of its result
  js "$2"; line "\"type\":\"user\",\"toolUseResult\":{\"status\":\"completed\"},\"message\":{\"role\":\"user\",\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"$1\",\"content\":[{\"type\":\"text\",\"text\":$REPLY}]}]}"
}
agent() { call "$1" Agent '{}'; result "$1" "$2"; } # id, result text: a helper in the foreground
notice() { # text -> a task notification of a helper in the background
  js "<task-notification><summary>Agent \"Pruefung\" finished</summary><result>$1</result></task-notification>"
  line "\"type\":\"user\",\"origin\":{\"kind\":\"task-notification\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
}
boundary() { line '"type":"system","subtype":"compact_boundary","content":"Conversation compacted","compactMetadata":{"trigger":"auto"}'; }
summary() { js "$1"; line "\"type\":\"user\",\"isCompactSummary\":true,\"message\":{\"role\":\"user\",\"content\":$REPLY}"; }

# The forge stand-in on PATH in $forge_bin (gh): `gh api repos/<o>/<r>/issues/<n> --jq ...` prints
# <SS_FORGE>/<o>_<r>_<n>.md (404 without it); `repos/<o>/<r>/issues?since=...` prints <SS_FORGE>/since-<o>_<r>.json
# (502 without it); `repos/<o>/<r>/issues/<n>/comments?since=...` prints <SS_FORGE>/comments-<o>_<r>_<n>.json ([]
# without it). Each call is logged to <SS_FORGE>/calls.log.
forge_bin="$fix/forge-bin"
use_forge() { # folder -> global forge, the stand-in written once
  forge="$1"; mkdir -p "$forge" "$forge_bin"; export STATE_CACHE_DIR="$fix/state-cache"
  [ -x "$forge_bin/gh" ] && return 0
  cat > "$forge_bin/gh" <<'EOF'
#!/usr/bin/env bash
# gh api [-i] [-H "If-None-Match: <etag>"] <path>. With -i an issue answers as the forge does: headers with an ETag
# (md5 of the file) and the body as JSON; a matching If-None-Match is a 304 with exit 1 (as gh), logged to
# calls-304.log as well as calls.log (ww3d/playbook#701).
inm=""; incl=""; p=""; shift
while [ $# -gt 0 ]; do
  case "$1" in -i) incl=1 ;; -H) inm="${2#If-None-Match: }"; shift ;; *) p="$1" ;; esac
  shift
done
printf '%s\n' "$p" >> "$SS_FORGE/calls.log"
r="${p#repos/}"
case "$p" in
  repos/*/issues\?since=*) k="${r%%/issues\?*}"; f="$SS_FORGE/since-${k//\//_}.json"
    [ -r "$f" ] || { echo "HTTP 502: Bad Gateway" >&2; exit 1; } ;;
  repos/*/issues/*/comments\?*) k="${r%%/comments\?*}"; k="${k/\/issues\//_}"; f="$SS_FORGE/comments-${k//\//_}.json"
    [ -r "$f" ] || { echo '[]'; exit 0; } ;;
  *) k="${r/\/issues\//_}"; f="$SS_FORGE/${k//\//_}.md"
    [ -r "$f" ] || { echo "HTTP 404: Not Found" >&2; exit 1; } ;;
esac
if [ -n "$incl" ]; then
  e="W/\"$(md5sum < "$f" | cut -d' ' -f1)\""
  if [ "$inm" = "$e" ]; then
    printf '%s\n' "$p" >> "$SS_FORGE/calls-304.log"
    printf 'HTTP/2.0 304 Not Modified\r\nEtag: %s\r\n\r\n' "$e"; echo "gh: HTTP 304" >&2; exit 1
  fi
  printf 'HTTP/2.0 200 OK\r\nEtag: %s\r\n\r\n' "$e"; jq -Rs '{body: .}' < "$f"; exit 0
fi
cat "$f"
EOF
  chmod +x "$forge_bin/gh"
}
body() { printf '%s\n' "$2" > "$forge/$1.md"; } # key owner_repo_N, text
# The state a save with exit 0 leaves: the cursor on line n of a transcript built with line(), the check time.
cs_state() { # project root, session, cursor line, checked (YYYY-MM-DDTHHMMZ), checkedAt (ISO), carriers...
  local root="$1" s="$2" n="$3" c="$4" a="$5" u
  shift 5
  printf -v u '%08d-aaaa-4bbb-8ccc-dddddddddddd' "$n"
  mkdir -p "$root/.agent/state"
  jq -n --argjson n "$n" --arg u "$u" --arg c "$c" --arg a "$a" \
    '{cursor: {transcript: "t", line: $n, uuid: $u}, checked: $c, checkedAt: $a, carriers: $ARGS.positional}' \
    --args "$@" > "$root/.agent/state/$s.json"
}
# The text of one section of a restore file, without its heading, and its boxes without the ids of the tick tool.
# heading, file
cs_sect() { sed -n "/^## $1\$/,/^## /{/^## /!p}" "$2" 2>/dev/null | sed -E 's/^- \[(.)\] K[0-9]+ /- [\1] /'; }
remind_event() { # session, transcript, [sub-agent id] -> the PostToolUse payload remind-before-compact.sh reads
  js "$1"; printf '{"session_id":%s' "$REPLY"; js "$2"
  printf ',"transcript_path":%s,"cwd":"/tmp","hook_event_name":"PostToolUse","tool_name":"Bash"' "$REPLY"
  if [ -n "${3:-}" ]; then js "$3"; printf ',"agent_id":%s' "$REPLY"; fi
  printf '}\n'
}

# Stop payloads: require-receipt.sh reads the transcript, block-announce-end.sh the last message.
stop_in() { # transcript, [stop_hook_active JSON, default false], [session id], [event name] -> a Stop payload
  js "$1"
  printf '{"transcript_path":%s' "$REPLY"
  if [ -n "${3:-}" ]; then js "$3"; printf ',"session_id":%s' "$REPLY"; fi
  if [ -n "${4:-}" ]; then js "$4"; printf ',"hook_event_name":%s' "$REPLY"; fi
  printf ',"stop_hook_active":%s}\n' "${2:-false}"
}
announce_event() { # last message, transcript -> a Stop payload carrying last_assistant_message
  local m; js "$1"; m="$REPLY"; js "$2"
  printf '{"last_assistant_message":%s,"transcript_path":%s,"stop_hook_active":false}\n' "$m" "$REPLY"
}
use_csnojq() { # a PATH without jq: the helpers the hooks need, each a wrapper around the real one
  csnojq="$fix/cs-nojq"; mkdir -p "$csnojq"
  for helper in sed wc tr date mkdir cat head tail rm mktemp mv grep sort timeout cygpath; do
    command -v "$helper" >/dev/null 2>&1 || continue
    # The rm of a hosted session may be a guard that runs the next rm on PATH, which would be this wrapper again:
    # rm gets the PATH from before, so the guard stays and ends at the real rm.
    through=""; [ "$helper" != rm ] || printf -v through 'PATH=%q ' "$PATH"
    printf '#!%s\n%sexec "%s" "$@"\n' "$(command -v bash)" "$through" "$(command -v "$helper")" > "$csnojq/$helper"
    chmod +x "$csnojq/$helper"
  done
}
cs_proj="$fix/cs-proj"; mkdir -p "$cs_proj/.agents/rules/local"
for f in chat.md pr.md local/ci-silence.md local/naming.md; do : > "$cs_proj/.agents/rules/$f"; done
lk_out() { # session, tool, [agent_id] -> the gate's raw output
  local s n t a=""
  js "$1"; s="$REPLY"; js "$2"; n="$REPLY"; js "$fix/compact-state.jsonl"; t="$REPLY"
  [ -z "${3:-}" ] || { js "$3"; a=",\"agent_id\":$REPLY"; }
  printf '{"session_id":%s,"transcript_path":%s,"cwd":"/tmp","hook_event_name":"PreToolUse","tool_name":%s,"tool_input":%s%s}' \
    "$s" "$t" "$n" "${LK_INPUT:-"{\"command\":\"ls\"}"}" "$a" \
    | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$repo_root" bash "$ruleread" 2>&1
}
lk_verdict() { # session, tool, [agent_id] -> LOCK where the lock denied, else PASS
  local out
  out="$(lk_out "$@")"
  case "$out" in *'this session is locked'*) printf 'LOCK' ;; *) printf 'PASS' ;; esac
}
# session, path, [startLine numLines [totalLines]; empty: a whole read], [project root], [agent_id] - a Read the
# recorder sees
lk_read() {
  local s p a="" off="" file='{}' part
  js "$1"; s="$REPLY"; js "$2"; p="$REPLY"
  [ -z "${5:-}" ] || { js "$5"; a=",\"agent_id\":$REPLY"; }
  if [ -n "${3:-}" ]; then
    read -r -a part <<<"$3"
    off=',"offset":1'
    file="{\"startLine\":${part[0]:-null},\"numLines\":${part[1]:-null},\"totalLines\":${part[2]:-null}}"
  fi
  printf '{"session_id":%s%s,"hook_event_name":"PostToolUse","tool_name":"Read","tool_input":{"file_path":%s%s},"tool_response":{"file":%s}}' \
    "$s" "$a" "$p" "$off" "$file" \
    | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="${4:-$repo_root}" bash "$recorder" >/dev/null 2>&1
}
lk_denies() { cat "$cs_gate/$1-compact-lock-denies" 2>/dev/null; } # session -> "<turn key> <count>"
lk_need() { # session, marker -> the number of lines "need=<marker> ..." in the session's lock file
  local c=0 l
  [ -f "$cs_gate/$1-compact-lock" ] || return 2
  while IFS= read -r l || [ -n "$l" ]; do [[ $l == "need=$2 "* ]] && c=$((c + 1)); done < "$cs_gate/$1-compact-lock"
  echo "$c"; [ "$c" -gt 0 ]
}
