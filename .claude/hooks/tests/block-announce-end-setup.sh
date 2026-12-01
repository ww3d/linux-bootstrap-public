# shellcheck shell=bash
# Shared setup of the block-announce-end sections under cases/, sourced after harness.sh.
# shellcheck disable=SC2154 # fix and announce come from harness.sh
# shellcheck disable=SC2034 # the variables below are read by the section files that source this one

ba_dir="$fix/announce"; mkdir -p "$ba_dir"
# The gate folder (log, switched-off lines) of every case in this section lies in the run folder, never on the machine.
export TMPDIR="$ba_dir/gate"; mkdir -p "$TMPDIR"
ba_msg() { # id, text -> one assistant entry with one text block
  local i; js "$1"; i="$REPLY"; js "$2"
  printf '{"type":"assistant","message":{"id":%s,"role":"assistant","content":[{"type":"text","text":%s}]}}\n' "$i" "$REPLY"
}
ba_tool() { # id -> one assistant entry with one tool_use block
  js "$1"
  printf '{"type":"assistant","message":{"id":%s,"role":"assistant","content":[{"type":"tool_use","id":"tu1","name":"Bash","input":{"command":"true"}}]}}\n' "$REPLY"
}
ba_user() { printf '%s\n' '{"type":"user","message":{"role":"user","content":"go"}}'; }
# Occurrences of a needle in a text, without a process.
ba_count() { # needle, haystack -> the number
  local r="$2" n=0
  while [[ $r == *"$1"* ]]; do r="${r#*"$1"}"; n=$((n + 1)); done
  echo "$n"
}
ba_nl() { local n="${1//[!$'\n']/}"; echo $(( ${#n} + 1 )); } # lines as `printf '%s\n' | wc -l` counts them
ba_stat_lines() { # the "line N: ..." rows of the stats output, CR removed, joined by |
  local cr=$'\r' l sl=""
  while IFS= read -r l; do l="${l//$cr/}"; case "$l" in 'line '*) sl+="${sl:+|}$l" ;; esac; done <<<"$1"
  printf '%s' "$sl"
}
ba_yes() { if "$@"; then echo 1; else echo 0; fi; }
ba_text() { # name, text -> a transcript whose last message carries only that text
  { ba_user; ba_msg m1 "$2"; } > "$ba_dir/$1.jsonl"
}
ba_run() { # transcript, stop_hook_active[, hook] -> BLOCK | WARN | ALLOW | ERR
  local out
  out="$(stop_in "$1" "${2:-false}" '' Stop | bash "${3:-$announce}" 2>/dev/null)"
  if   has_text '"decision":"block"' "$out"; then echo BLOCK
  elif has_text 'systemMessage' "$out"; then echo WARN
  elif [ -z "$out" ]; then echo ALLOW; else echo ERR; fi
}

# The mutants sit outside the hooks folder: they find lib/tempdir.sh beside them, as the hook does.
mkdir -p "$ba_dir/lib"; cp "$hooks/lib/tempdir.sh" "$ba_dir/lib/"
mutant="$ba_dir/mutant.sh"

# Self-measurement (ww3d/playbook#515): the log lives in the gate folder of a TMPDIR inside the test folder.
ba_tmp="$ba_dir/tmp"; ba_log="$ba_tmp/claude-rule-gate/announce-log.jsonl"
ba_stop() { # payload[, hook] -> the hook's output
  printf '%s' "$1" | TMPDIR="$ba_tmp" bash "${2:-$announce}" 2>/dev/null
}
ba_ev() { # text, session[, transcript] -> a Stop payload
  local m s; js "$1"; m="$REPLY"; js "$2"; s="$REPLY"
  printf '{"last_assistant_message":%s,"session_id":%s,"stop_hook_active":false' "$m" "$s"
  if [ -n "${3:-}" ]; then js "$3"; printf ',"transcript_path":%s' "$REPLY"; fi
  printf '}\n'
}
rm -rf "$ba_tmp"; mkdir -p "$ba_tmp"
ba_fill='{"ts":"2999-01-01T00:00:00Z","session_id":"s-fill","outcome":"false","hits":[]}'
