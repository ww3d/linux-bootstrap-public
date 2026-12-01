#!/usr/bin/env bash
# Shared setup of the leak-gates*.sh sections, sourced after harness.sh: a project per case, save, restore, the tick
# tool and the read files (ww3d/playbook#750). Defined here, not taken from the other setups, so a section reads the
# same against the hooks before the leak was closed.
# shellcheck disable=SC2034,SC2154 # the sections read these variables, harness.sh sets the ones read here

export STATE_CACHE_DIR="$fix/state-cache"
use_forge "$fix/lg-forge"
lg_five="## Step and todos|## Rule files to reread|## The maintainer's sentences since the cursor|## Open entries|## Reference|"
lg_eight='## Step and todos|## Rule files to reread|## History without a carrier|## Carriers changed since checked|'
lg_eight+="## The maintainer's sentences since the cursor|## Messages of other sessions since the cursor|"
lg_eight+='## Helper results since the cursor|## Tool additions|'
lg_heads() { grep '^## ' "$1" 2>/dev/null | tr -d '\r' | tr '\n' '|'; } # file -> its section headings, each ending in |
lg_sect() { sed -n "/^## $1\$/,/^## /{/^## /!p}" "$2" 2>/dev/null | tr -d '\r'; } # heading, file -> its text

lg_proj() { # name -> a project of its own (each keeps its own registry and cuts.jsonl), its path in global p
  p="$fix/lg-$1"; mkdir -p "$p/.agent/state" "$p/.agents/rules"; : > "$p/.agents/rules/chat.md"
}
lg_save() { # project, session, transcript [, args...] -> global out, rc
  local root="$1" s="$2" t="$3"; shift 3
  out="$(cd "$root" && PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$root" \
    CLAUDE_CODE_SESSION_ID="$s" bash "$hooks/session-state.sh" save --transcript "$t" "$@" 2>&1)"; rc=$?
}
lg_ticks() { # project, args... -> the output of ticks.sh
  local root="$1"; shift
  (cd "$root" && CLAUDE_PROJECT_DIR="$root" TMPDIR="$cs_tmp" bash "$hooks/ticks.sh" "$@" < /dev/null 2>&1)
}
lg_restore() { # project, session, transcript [, PATH] -> the restore after a compaction, global rrc
  printf 'instructed=1\n' > "$cs_gate/$2-compact-rules"
  restore_event "$2" "$3" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$1" PATH="${4:-$PATH}" "$BASH" "$restore_cs" > /dev/null 2>&1
  rrc=$?
}
# project, session, transcript -> a compaction appended, its summary holding the check line of the last save
lg_compact() {
  local cl; cl="$(lg_state "$1" "$2" '.checkLine // ""')"
  { boundary; summary "Summary: ${cl%% · stale check:*}"; } >> "$3"
}
lg_rfile() { printf '%s/.agent/state/%s-restore.md' "$1" "$2"; }     # project, session -> restore.md
lg_afile() { printf '%s/.agent/state/%s-restore-all.md' "$1" "$2"; } # project, session -> restore-all.md
lg_state() { jq -r "$3" "$1/.agent/state/$2.json" 2>/dev/null | tr -d '\r'; } # project, session, jq filter
lg_cuts() { # project, session, jq filter -> the filter over the session's lines of cuts.jsonl, one per line
  jq -r --arg s "$2" "select(.session == \$s) | $3" "$1/.agent/state/cuts.jsonl" 2>/dev/null | tr -d '\r'
}
# file, grep arguments -> the matching lines, 0 without it
lg_hits() { if [ -f "$1" ]; then grep -c "${@:2}" "$1"; else echo 0; fi; }
lg_bytes() { wc -c < "$1" 2>/dev/null | tr -d ' ' || echo 0; } # file -> its size in bytes
# limit, file -> yes when the file stands and holds at most the limit, else no with its size
lg_max() { [ -s "$2" ] && [ "$(lg_bytes "$2")" -le "$1" ] && echo yes || echo "no ($(lg_bytes "$2") bytes)"; }
