#!/usr/bin/env bash
# Shared setup of the session-state-save*.sh sections, sourced after harness.sh: the project, the forge stand-in, save,
# the work list and the closing of its boxes.
# shellcheck disable=SC2034,SC2154 # the sections read these variables, harness.sh sets the ones read here

ss="$hooks/session-state.sh"
proj="$fix/ss-proj"; mkdir -p "$proj"
# The forge stand-in and the transcript lines come from the harness (use_forge, line, human, said, peer, agent).
use_forge "$fix/ss-forge"
save() { # args... -> output, global rc; session ss1 unless SS_SESSION
  out="$(cd "$proj" && PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
    CLAUDE_CODE_SESSION_ID="${SS_SESSION:-ss1}" bash "$ss" save "$@" 2>&1)"; rc=$?
}
# The work list without the box ids of the tick tool, so a box reads as its candidate.
list() { sed -E 's/^- \[(.)\] K[0-9]+ /- [\1] /' "$proj/.agent/state/${SS_SESSION:-ss1}-save.md" 2>/dev/null; }
# Closes boxes of a work list with the tool, "ungeprueft" with a reason, each in a tool call of its own; without ids
# every open box.
ss_close() { # session, reason [, ids...]
  local s="$1" why="$2" id ids; shift 2
  if [ $# -gt 0 ]; then ids=("$@"); else mapfile -t ids < <(grep -oE '^- \[ \] K[0-9]+' "$proj/.agent/state/$s-save.md" | cut -d' ' -f4); fi
  for id in "${ids[@]}"; do
    ticks_tx_call "toolu_${s}_$id" "$fix/$s-tool.jsonl"
    (cd "$proj" && TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" TICKS_TRANSCRIPT="$fix/$s-tool.jsonl" \
      bash "$hooks/ticks.sh" close "$id" ungeprueft "$why" --list "$proj/.agent/state/$s-save.md" > /dev/null 2>&1)
  done
}
