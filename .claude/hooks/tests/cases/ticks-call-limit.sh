#!/usr/bin/env bash
# Hook suite section: ticks.sh, at most three closings per tool call
# Run alone: bash .claude/hooks/tests/cases/ticks-call-limit.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../ticks-setup.sh
. "$here/ticks-setup.sh"

echo "== at most three closings per tool call, none without the transcript =="
new_world; : > "$TICKS_TRANSCRIPT"; tool_call toolu_D
v="$(new_list four 4)"
for k in K1 K2 K3; do close "$k" ungeprueft "Grund $k" --list "$v" >/dev/null; done
out="$(close K4 ungeprueft "Grund K4" --list "$v")"; rc=$?
expect "the fourth closing in one tool call is refused" "1 ' '" "$rc '$(mark_of "$v" K4)'"
if has_text 'at most three' "$out"; then ok "  it says at most three per call" "said"; else bad "  it says at most three per call" "$out" "said"; fi
tool_call toolu_E
out="$(close K4 ungeprueft "Grund K4" --list "$v")"; rc=$?
expect "the next tool call may close it" "0" "$rc"
v="$(new_list notranscript 1)"
out="$(TICKS_TRANSCRIPT="$t/none.jsonl" bash "$ticks" close K1 ungeprueft "Grund" --list "$v" 2>&1)"; rc=$?
expect "without a readable transcript nothing closes" "1 ' '" "$rc '$(mark_of "$v" K1)'"

# Helpers share the session id: each counts its own three, from its own transcript under <sid>/subagents/; the call is
# the newest tool_use whose command closes the box (ww3d/playbook#734).
hp="$t/cfg/projects/p"; mkdir -p "$hp/sid-h/subagents"
helper_call() { # file, tool_use id, box ids -> a Bash call whose command closes those boxes
  jq -nc --arg id "$2" --arg c "$(printf 'bash .claude/hooks/ticks.sh close %s ungeprueft Grund; ' "${@:3}")" \
    '{type: "assistant", message: {content: [{type: "tool_use", id: $id, name: "Bash", input: {command: $c}}]}}' >> "$1"
}
: > "$hp/sid-h/subagents/agent-a.jsonl"; : > "$hp/sid-h/subagents/agent-b.jsonl"
helper_call "$hp/sid-h/subagents/agent-a.jsonl" toolu_HA K1 K2 K3 K7
helper_call "$hp/sid-h/subagents/agent-b.jsonl" toolu_HB K4 K5 K6 K8
printf '{"type":"assistant","message":{"content":[{"type":"tool_use","id":"toolu_HM","name":"Agent","input":{}}]}}\n' > "$hp/sid-h.jsonl"
v="$(new_list helpers 8)"
hclose() { TICKS_TRANSCRIPT='' CLAUDE_CONFIG_DIR="$t/cfg" CLAUDE_CODE_SESSION_ID=sid-h bash "$ticks" close "$1" ungeprueft "Grund $1" --list "$v" 2>&1; }
n=0; for k in K1 K2 K3 K4 K5 K6; do hclose "$k" >/dev/null && n=$((n + 1)); done
expect "two helpers: three closings each are taken" 6 "$n"
expect "  each journal entry names the helper's own call" "toolu_HA toolu_HA toolu_HA toolu_HB toolu_HB toolu_HB" \
  "$(jq -r '[.journal[].toolUse // empty] | join(" ")' "${v%.md}.json" | tr -d '\r')"
out="$(hclose K7)"; rc=$?
expect "two helpers: the fourth of the first helper is refused" "1 ' '" "$rc '$(mark_of "$v" K7)'"
out="$(hclose K8)"; rc=$?
expect "two helpers: the fourth of the second helper is refused" "1 ' '" "$rc '$(mark_of "$v" K8)'"
# The session writes on while a helper runs, and closed the same box earlier: its answered call is not the running one.
v="$(new_list helpers-late 1)"
jq -nc '{type: "assistant", timestamp: "2026-11-25T15:00:00Z", message: {content: [{type: "tool_use", id: "toolu_HC", name: "Bash",
  input: {command: "bash .claude/hooks/ticks.sh close K1 ungeprueft Grund"}}]}}' > "$hp/sid-h/subagents/agent-c.jsonl"
jq -nc '{type: "assistant", timestamp: "2026-11-25T14:00:00Z", message: {content: [{type: "tool_use", id: "toolu_PO", name: "Bash",
  input: {command: "bash .claude/hooks/ticks.sh close K1 ungeprueft Grund"}}]}}' >> "$hp/sid-h.jsonl"
jq -nc '{type: "user", timestamp: "2026-11-25T14:00:01Z", message: {content: [{type: "tool_result", tool_use_id: "toolu_PO", content: "K1 ungeprueft"}]}}' \
  >> "$hp/sid-h.jsonl"
touch -d '+1 minute' "$hp/sid-h.jsonl" 2>/dev/null || touch "$hp/sid-h.jsonl"
out="$(hclose K1)"; rc=$?
expect "a newer session transcript with an answered close of the same box: the helper's running call counts" "0 toolu_HC" \
  "$rc $(jq -r '[.journal[].toolUse // empty] | last' "${v%.md}.json" | tr -d '\r')"
# Without a process the running call is the one whose command names the box: the call before it never stands in.
v="$(new_list unnamed 2)"; : > "$TICKS_TRANSCRIPT"
jq -nc '{type: "assistant", message: {content: [{type: "tool_use", id: "toolu_U", name: "Bash", input: {command: "bash cl.sh 1"}}]}}' >> "$TICKS_TRANSCRIPT"
out="$(bash "$ticks" close K1 ungeprueft Grund --list "$v" 2>&1)"; rc=$?
expect "fallback: a running call that names no box refuses" "1 ' '" "$rc '$(mark_of "$v" K1)'"
check_contains "  one sentence with the reason" "no running call in the transcript names K1" "$out"
expect "  and nothing else" 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"

echo "== at most three closings per process of the tool call (ww3d/playbook#750) =="
# The test script plays the agent host: every child it starts is one tool call. No transcript is read.
if [ -r "/proc/$$/winpid" ]; then read -r host < "/proc/$$/winpid"; else host=$$; fi
printf '#!/usr/bin/env bash\nfor k in "$@"; do bash "%s" close "$k" ungeprueft "Grund $k" --list "$TICKS_LIST" || true; done\n' "$ticks" > "$t/close-all.sh"
pcall() { # log name, ids -> one tool call: a shell the host started, closing the boxes in a loop
  local log="$1"; shift
  CLAUDE_PID="$host" TICKS_TRANSCRIPT="$t/none.jsonl" TICKS_LIST="$v" bash "$t/close-all.sh" "$@" > "$t/$log.out" 2>&1
}
calls_of() { jq -r '[.journal[].toolUse // empty] | group_by(.) | map(length | tostring) | join(" ")' "${v%.md}.json" | tr -d '\r'; }
v="$(new_list proc-two 8)"
pcall p1 K1 K2 K3; pcall p2 K4 K5 K6
expect "two calls shortly after each other: three each" "3 3" "$(calls_of)"
v="$(new_list proc-loop 8)"
pcall p3 K1 K2 K3 K4
expect "four in one loop: three taken, one refused" "3 ' '" "$(calls_of) '$(mark_of "$v" K4)'"
check_contains "  it says at most three per call" 'at most three' "$(cat "$t/p3.out")"
v="$(new_list proc-helpers 8)"
pcall p4 K1 K2 K3 & pcall p5 K4 K5 K6 & wait
expect "two parallel calls whose script names no box literally: three each" "3 3" "$(calls_of)"
v="$(new_list proc-nohost 1)"; : > "$TICKS_TRANSCRIPT"; tool_call toolu_N
CLAUDE_PID=999999999 bash "$ticks" close K1 ungeprueft Grund --list "$v" > "$t/p6.out" 2>&1; rc=$?
expect "a host that is no ancestor: the transcript decides" "0 toolu_" "$rc $(jq -r '[.journal[].toolUse // empty] | last | .[0:6]' "${v%.md}.json" | tr -d '\r')"

finish
