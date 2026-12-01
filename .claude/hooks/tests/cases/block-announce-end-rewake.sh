#!/usr/bin/env bash
# Hook suite section: block-announce-end.sh, the late wake, the self-learning and the log it rewrites
# Run alone: bash .claude/hooks/tests/cases/block-announce-end-rewake.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../block-announce-end-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../block-announce-end-setup.sh"

# Late wake (ww3d/playbook#515): in an interactive terminal session a hit waits for a wake instead of blocking.
rw_text='Als Naechstes baue ich die Doku.'
rw_t="$ba_dir/rw.jsonl"; { ba_user; ba_msg m1 "$rw_text"; } > "$rw_t"
rw_grown="$ba_dir/rw-grown.jsonl"; { ba_user; ba_msg m1 "$rw_text"; ba_user; } > "$rw_grown"
rw_next="$ba_dir/rw-next.jsonl"; { ba_user; ba_msg m1 "$rw_text"; ba_msg m2 'Etwas anderes.'; } > "$rw_next"
rw_tool="$ba_dir/rw-tool.jsonl"; { ba_user; ba_tool m1; } > "$rw_tool"
ba_sync() { # entrypoint, remote, session[, transcript] -> the output of the synchronous entry
  ba_ev "$rw_text" "$3" "${4-$rw_t}" | CLAUDE_CODE_ENTRYPOINT="$1" CLAUDE_CODE_REMOTE="$2" TMPDIR="$ba_tmp" bash "$announce" 2>/dev/null
}
ba_wake() { # entrypoint, session, transcript[, hook] -> "<exit code>:<stderr>" of the --rewake entry, waiting 0 seconds
  local err rc
  err="$(ba_ev "$rw_text" "$2" "$3" | CLAUDE_CODE_ENTRYPOINT="$1" ANNOUNCE_REWAKE_SECONDS=0 TMPDIR="$ba_tmp" bash "${4:-$announce}" --rewake 2>&1 >/dev/null)"; rc=$?
  printf '%s:%s' "$rc" "${err//$'\r'/}"
}
ba_last() { tail -n 1 "$ba_log" | jq -r "$1" | tr -d '\r'; }
ba_blocks() { if has_text '"decision":"block"' "$1"; then echo BLOCK; else echo ALLOW; fi; }

rm -f "$ba_log"
out="$(ba_sync cli '' s-rw)"
expect 'rewake: in a terminal session the synchronous entry blocks nothing' '' "$out"
expect 'rewake: it logs the hit as pending with the mode rewake' 'pending rewake' "$(ba_last '"\(.outcome) \(.mode)"')"
r="$(ba_wake cli s-rw "$rw_t")"
expect 'rewake: the wake entry wakes with the message when nothing moved' '2:1' "${r%%:*}:$(ba_yes has_text 'Announced without the act' "$r")"
expect 'rewake: the woken hit is logged rewoken' 'rewoken' "$(ba_last .outcome)"
expect 'rewake: the wake asks for no character' 0 "$(ba_yes has_text '·' "$r")"
expect 'rewake: it wakes a hit at most once (no pending line left)' '0:' "$(ba_wake cli s-rw "$rw_t")"

# The wake entry may start before the synchronous one has written its line (empty or missing log at the start).
rm -f "$ba_log"
# A race of two entries, which a replay cannot repeat.
export PLAYBOOK_PARITY_SKIP=1
( sleep 1; ba_sync cli '' s-rw >/dev/null ) &
err="$(ba_ev "$rw_text" s-rw "$rw_t" | CLAUDE_CODE_ENTRYPOINT=cli ANNOUNCE_REWAKE_SECONDS=3 ANNOUNCE_REWAKE_POLL=1 TMPDIR="$ba_tmp" bash "$announce" --rewake 2>&1 >/dev/null)"; rc=$?
wait
expect 'rewake: a log still missing at the start does not stop the wake' '2:rewoken' "$rc:$(ba_last .outcome)"
unset PLAYBOOK_PARITY_SKIP
rm -f "$ba_log"

rm -f "$ba_log"; ba_sync cli '' s-rw >/dev/null
expect 'rewake: a session that went on (a user entry after the message) is not woken' '0:' "$(ba_wake cli s-rw "$rw_grown")"
expect 'rewake: a newer assistant message is not woken either' '0:' "$(ba_wake cli s-rw "$rw_next")"
expect 'rewake: a tool call after the message is not woken' '0:' "$(ba_wake cli s-rw "$rw_tool")"
expect 'rewake: the hit stays pending when nothing was woken' pending "$(ba_last .outcome)"
ba_stop "$(ba_ev 'Etwas anderes.' s-rw)" >/dev/null
expect 'rewake: the next stop labels the unblocked hit woken' woken "$(ba_last .outcome)"

rm -f "$ba_log"
out="$(ba_sync sdk-cli '' s-rw)"
expect 'rewake: a headless run blocks at once' 'BLOCK block' "$(ba_blocks "$out") $(ba_last .mode)"
expect 'rewake: and its wake entry does nothing' '0:' "$(ba_wake sdk-cli s-rw "$rw_t")"
rm -f "$ba_log"
expect 'rewake: a web session blocks at once' BLOCK "$(ba_blocks "$(ba_sync cli true s-rw)")"
expect 'rewake: without a transcript the hit blocks at once' BLOCK "$(ba_blocks "$(ba_sync cli '' s-rw '')")"
out="$(ba_ev "$rw_text" '' "$rw_t" | CLAUDE_CODE_ENTRYPOINT=cli TMPDIR="$ba_tmp" bash "$announce" 2>/dev/null)"
expect 'rewake: without a session id the hit blocks at once' BLOCK "$(ba_blocks "$out")"
rm -rf "$ba_tmp/claude-rule-gate"; : > "$ba_tmp/claude-rule-gate"
expect 'rewake: with a log that cannot be written the hit blocks at once' BLOCK "$(ba_blocks "$(ba_sync cli '' s-rw)")"
rm -f "$ba_tmp/claude-rule-gate"; mkdir -p "$ba_tmp/claude-rule-gate"

# The answer to a wake is labelled like an answer to a block and not checked for waking again.
rm -f "$ba_log"; ba_sync cli '' s-ans >/dev/null; ba_wake cli s-ans "$rw_t" >/dev/null
out="$(ba_stop "$(ba_ev "$rw_text" s-ans)")"
expect 'rewake: the answer to a wake with an announcement is not checked again' '' "$out"
expect 'rewake: and it labels the wake text' 'false 1' "$(ba_last .outcome) $(wc -l < "$ba_log" | tr -d ' ')"
rm -f "$ba_log"; ba_sync cli '' s-ans >/dev/null; ba_wake cli s-ans "$rw_t" >/dev/null
ba_stop "$(ba_ev 'Fertig.' s-ans)" >/dev/null
expect 'rewake: an answer without an act to a wake labels it false' false "$(ba_last .outcome)"

mutant="$ba_dir/mutant.sh"
sed 's/\[ "\$now" = "\$bare" \]/true/' "$announce" > "$mutant"
rm -f "$ba_log"; ba_sync cli '' s-mut >/dev/null
r="$(ba_wake cli s-mut "$rw_grown" "$mutant")"
expect 'mutation: without the transcript check a session that went on is woken' '2' "${r%%:*}"
sed 's/rewake_capable && \[ -n "\$transcript" \]/false \&\& [ -n "$transcript" ]/' "$announce" > "$mutant"
rm -f "$ba_log"
out="$(ba_ev "$rw_text" s-mut "$rw_t" | CLAUDE_CODE_ENTRYPOINT=cli TMPDIR="$ba_tmp" bash "$mutant" 2>/dev/null)"
expect 'mutation: without the late wake a terminal session blocks' BLOCK "$(ba_blocks "$out")"

# Self-learning: a line with 5 labelled hits and no real one is switched off on this machine; at most half of the lines.
ba_off="$ba_tmp/claude-rule-gate/announce-off.txt"
ba_hitline() { # outcome, line numbers... -> one log line
  local o="$1" l; shift; l="$(printf '%s,' "$@")"
  printf '{"ts":"2999-01-01T00:00:00Z","session_id":"s-l","outcome":"%s","hits":[{"s":"x","lines":[%s]}]}\n' "$o" "${l%,}"
}
ba_learn() { TMPDIR="$ba_tmp" bash "$announce" --learn "$@" </dev/null 2>&1 | tr -d '\r'; }
rm -f "$ba_off"
{ for ((ba_i = 0; ba_i < 5; ba_i++)); do ba_hitline false 1 3; done; for ((ba_i = 0; ba_i < 4; ba_i++)); do ba_hitline false 5; done
  for ((ba_i = 0; ba_i < 5; ba_i++)); do ba_hitline false 7; done; ba_hitline real 7; } > "$ba_log"
out="$(ba_learn)"
expect 'learn: lines 1 and 3 have 5 false hits and no real one: switched off' '1 3' "$(paste -sd ' ' "$ba_off" | tr -d '\r')"
expect 'learn: the summary counts them against all pattern lines' 1 "$(ba_yes has_text '2 of ' "$out")"
expect 'learn: line 5 with 4 hits and line 7 with a real one stay on' absent "$(grep -qx -e 5 -e 7 "$ba_off" && echo present || echo absent)"
out="$(ba_learn --report)"
expect 'learn: the report lists the switched-off lines with their numbers' '1:1' \
  "$(ba_yes has_text 'line 1: 5 labelled, real 0, false 5, text 0' "$out"):$(ba_yes has_text 'Proposal to strike' "$out")"
ba_text rw-line1 'Ich werde Kaffee kochen.'
expect 'learn: a sentence only a switched-off line matches passes' ALLOW "$(TMPDIR="$ba_tmp" ba_run "$ba_dir/rw-line1.jsonl")"
ba_hitline real 1 >> "$ba_log"; ba_learn >/dev/null
expect 'learn: a later real hit switches the line on again' 3 "$(paste -sd ' ' "$ba_off" | tr -d '\r')"
expect 'learn: the sentence blocks again' BLOCK "$(ba_run "$ba_dir/rw-line1.jsonl")"
ba_n="$(ba_learn | sed -n 's/^[0-9]* of \([0-9]*\) pattern.*/\1/p')"
{ for ((ba_k = 1; ba_k <= ba_n; ba_k++)); do for ((ba_i = 0; ba_i < 5; ba_i++)); do ba_hitline false "$ba_k"; done; done; } > "$ba_log"
ba_learn >/dev/null
expect 'learn: at most half of the pattern lines are ever switched off' "$((ba_n / 2))" "$(wc -l < "$ba_off" | tr -d ' ')"
rm -f "$ba_log" "$ba_off"; ba_learn >/dev/null
expect 'learn: without a log nothing is switched off' absent "$([ -e "$ba_off" ] && echo present || echo absent)"
# The hook learns by itself at every 25th logged hit, after its decision.
for ((ba_i = 0; ba_i < 5; ba_i++)); do ba_hitline false 1; done > "$ba_log"
printf '24\n' > "$ba_tmp/claude-rule-gate/announce-learn.count"
out="$(ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-auto)")"
expect 'learn: the 25th hit still blocks' BLOCK "$(ba_blocks "$out")"
expect 'learn: and the hook has switched line 1 off by itself' 1 "$(head -n 1 "$ba_off" | tr -d '\r')"
expect 'learn: the counter starts again' 0 "$(tr -d '\r\n' < "$ba_tmp/claude-rule-gate/announce-learn.count")"
rm -f "$ba_off" "$ba_tmp/claude-rule-gate/announce-learn.count"
sed 's/ and \.r == 0)/)/' "$announce" > "$mutant"
{ ba_hitline false 1; ba_hitline false 1; ba_hitline false 1; ba_hitline false 1; ba_hitline real 1; } > "$ba_log"
TMPDIR="$ba_tmp" bash "$mutant" --learn </dev/null >/dev/null 2>&1
expect 'mutation: without the no-real condition a line with a real hit is switched off' 1 "$(head -n 1 "$ba_off" 2>/dev/null | tr -d '\r')"
rm -f "$ba_off"

# The stats count the new outcomes.
{ ba_hitline woken 5; ba_hitline rewoken 5; ba_hitline false 5; } > "$ba_log"
out="$(TMPDIR="$ba_tmp" bash "$announce" --stats </dev/null 2>&1)"
expect 'stats: woken and rewoken have their own columns' 'line 5: 3 0 1 0 1 1 0 0' "$(ba_stat_lines "$out")"
rm -f "$ba_log"

# Files read in their exact form, and what stays where a log is rewritten or cannot be summed up.
printf '01\n' > "$ba_off"
expect 'learn: a number with a leading zero switches no line off' BLOCK "$(TMPDIR="$ba_tmp" ba_run "$ba_dir/rw-line1.jsonl")"
rm -f "$ba_off" "$ba_log"; printf '+24\n' > "$ba_tmp/claude-rule-gate/announce-learn.count"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-plus)" >/dev/null
expect 'learn: a count that is no plain number starts again at 1' 1 "$(tr -d '\r\n' < "$ba_tmp/claude-rule-gate/announce-learn.count")"
rm -f "$ba_tmp/claude-rule-gate/announce-learn.count"
{ printf '%s\n' "$ba_fill" '{"ts":"2000-01-01T00:00:00Z","session_id":"s-old","outcome":"pending","hits":[]}'
  for ((ba_i = 0; ba_i < 1998; ba_i++)); do printf '%s\n' "$ba_fill"; done; } > "$ba_log"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-cap)" >/dev/null
expect 'log: the cap labels no waiting line stale' '2000 pending' \
  "$(wc -l < "$ba_log" | tr -d ' ') $(head -n 1 "$ba_log" | jq -r '.outcome' | tr -d '\r')"
printf '%s\n' '{"ts":"2999-01-01T00:00:00Z","session_id":"a","outcome":"real","hits":["x"]}' > "$ba_log"
out="$(TMPDIR="$ba_tmp" bash "$announce" --stats </dev/null 2>&1)"
expect 'stats: hits of another form give the head, then what failed' '2:1:1' \
  "$(ba_nl "$out"):$(ba_yes has_text '1 hits in the announce log' "$out"):$(ba_yes has_text 'could not be read' "$out")"
rm -f "$ba_log"

finish
