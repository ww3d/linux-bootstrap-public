#!/usr/bin/env bash
# Shared setup of the succession-start*.sh sections, sourced after harness.sh: the project, the predecessor and its
# transcripts, the succession file, the start hook and the check lines.
# shellcheck disable=SC2034,SC2154 # the sections read these variables, harness.sh sets the ones read here

ss="$hooks/session-state.sh"
proj="$fix/su-proj"; mkdir -p "$proj/.agents/rules" "$proj/.agent"
printf '# chat\n' > "$proj/.agents/rules/chat.md"
use_forge "$fix/su-forge"
cfg="$fix/su-cfg"; mkdir -p "$cfg/projects/p"
pw="$fix/su-pred-clone"; mkdir -p "$pw/.agent/state"

# The predecessor's run: a sentence before its save at L3, one between, one after the bookmark at L4.
pt="$fix/su-run-1.jsonl"; fresh
{
  human 'Bitte den Export Seidenreiher bauen.'
  said 'Ich baue den Export Seidenreiher.'
  said 'Gesichert.'
  human 'Auch den Albatros pruefen.'
  said 'Mache ich.'
  human 'Und vergiss den Kormoranflug-Bericht nicht.'
} > "$pt"
# A second run of the predecessor (a revive): one more sentence.
pt2="$fix/su-run-2.jsonl"; fresh
{ said 'Wieder da.'; human 'Dann noch der Pelikan-Abgleich.'; } > "$pt2"

su_file() { # task, transcripts... -> the succession file of the project
  local task="$1"; shift
  jq -n --arg t "$task" --arg w "$pw" '{v: 1, why: "succeeds", predecessor: {name: "dev-alt-1", id: "sess_alt1", kind: "dev"},
    task: (if $t == "" then null else $t end), transcripts: $ARGS.positional, workDir: $w}' --args "$@" > "$proj/.agent/succession.json"
}
su_event() { # session, source, [event name], [reason] -> a SessionStart (or SessionEnd) payload
  local s t
  js "$1"; s="$REPLY"; js "$fix/su-own-$1.jsonl"; t="$REPLY"
  printf '{"session_id":%s,"transcript_path":%s,"hook_event_name":"%s","source":"%s","reason":"%s"}' \
    "$s" "$t" "${3:-SessionStart}" "$2" "${4:-}"
}
su_start() { # session, [source], [event], [reason], [env assignments]... -> the hook's output
  local s="$1" src="${2:-startup}" ev="${3:-SessionStart}" why="${4:-}"
  shift; [ $# -eq 0 ] || shift; [ $# -eq 0 ] || shift; [ $# -eq 0 ] || shift
  [ -e "$fix/su-own-$s.jsonl" ] || { fresh; said 'Ich lese den Stand ein.' > "$fix/su-own-$s.jsonl"; }
  su_event "$s" "$src" "$ev" "$why" | env "$@" PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
    CLAUDE_CONFIG_DIR="$cfg" "$BASH" "$restore_cs" 2>&1
}
hand_back() { # check line -> the carrier's body with it in "## Hand-back"
  body ww3d_demo_9 "## Open points

- [ ] Bitte den Export Seidenreiher bauen.

## Hand-back

\`$1\`"
}
rf() { printf '%s/.agent/state/%s-restore.md' "$proj" "$1"; }
# The whole stand beside it (ww3d/playbook#750): the head, the history and the carriers changed stand there.
rfa() { printf '%s/.agent/state/%s-restore-all.md' "$proj" "$1"; }
hist_of() { cs_sect 'History without a carrier' "$(rfa "$1")"; }
valve_turns() { # session -> the verdict after three denials in one turn, then the one in the next turn
  local t="$fix/su-own-$1.jsonl"
  rm -f "$cs_gate/$1-compact-lock-denies"
  tx_n=50; human 'Weiter.' >> "$t"
  lk_verdict "$1" Bash > /dev/null; lk_verdict "$1" Bash > /dev/null; lk_verdict "$1" Bash > /dev/null
  printf '%s ' "$(lk_verdict "$1" Bash)"
  tx_n=55; human 'Und weiter.' >> "$t"
  lk_verdict "$1" Bash
}
own_line="checked: 2026-11-12T1003Z · cursor: $pt L3 00000003-aaaa-4bbb-8ccc-dddddddddddd"
foreign_line="checked: 2026-11-12T1003Z · cursor: /home/u/.claude/projects/x/other-session.jsonl L2 00000002-aaaa-4bbb-8ccc-dddddddddddd"
