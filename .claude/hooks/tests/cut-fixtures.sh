# shellcheck shell=bash
# shellcheck disable=SC2154,SC2034 # hooks, fix and cs_* come from harness.sh; the section reads what is set here
# Sourced by the sections of the report after a cut (cases/cut-report.sh, cases/cut-at-once.sh): the project, the
# transcript lines, the restore and the turn end. The section sets cut_proj_name, the name of its own project folder.
ss="$hooks/session-state.sh"
proj="$fix/${cut_proj_name:?}"; mkdir -p "$proj/.agents/rules"
printf '9.8.7\n' > "$proj/VERSION"
printf '# chat\n' > "$proj/.agents/rules/chat.md"
# Its own repository with an origin: the repo field comes from there, never from the checkout around the suite.
git init -q "$proj" && git -C "$proj" remote add origin https://github.com/acme/widget.git
cuts="$proj/.agent/state/cuts.jsonl"

# Transcript lines beside the harness's own: an answer with usage, a boundary with its numbers, a lock denial.
ans() { # message id, input, cache write, cache read, output
  line "\"type\":\"assistant\",\"message\":{\"id\":\"$1\",\"role\":\"assistant\",\"model\":\"claude-opus-5-5\",\"content\":[{\"type\":\"text\",\"text\":\"x\"}],\"usage\":{\"input_tokens\":$2,\"cache_creation_input_tokens\":$3,\"cache_read_input_tokens\":$4,\"output_tokens\":$5}}"
}
# A boundary's uuid stands once in a cuts file, so each transcript's boundaries get a uuid group of their own.
cuts_n=0
fresh() { tx_n=0; cuts_n=$((cuts_n + 1)); printf -v cut_group 'b%03d' "$cuts_n"; }
cut() { # trigger, preTokens, postTokens
  TX_UUID_GROUP="$cut_group" line "\"type\":\"system\",\"subtype\":\"compact_boundary\",\"isSidechain\":false,\"content\":\"Conversation compacted\",\"compactMetadata\":{\"trigger\":\"$1\",\"preTokens\":$2,\"postTokens\":$3,\"durationMs\":900}"
}
denied() { # tool id, n of 3
  call "$1" Bash '{"command":"ls"}'
  js "After the compaction this session is locked until it has read in full with the Read tool:
- /x/restore.md
Sub-agents are not locked. Valve: denial $2 of 3 in this turn; after the third the rest of this turn passes."
  line "\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":[{\"type\":\"tool_result\",\"tool_use_id\":\"$1\",\"is_error\":true,\"content\":$REPLY}]}"
}
restore() { # session, transcript -> the SessionStart hook of the compaction
  restore_event "$1" "$2" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" "$BASH" "$restore_cs" > /dev/null 2>&1
  # The marker's time on the fixture clock (the boundaries come at 10:mm), as the hook stamps it before the boundary.
  [ ! -f "$cs_gate/$1-cut-pending" ] || sed -i 's/^at=.*/at=2026-11-12T10:00:00Z/' "$cs_gate/$1-cut-pending"
}
stop() { # session, transcript, [PATH] -> the Stop hook's output
  stop_in "$2" false "$1" | TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" PATH="${3:-$PATH}" bash "$stop" 2>&1
}
read_all() { # session -> every need of its lock read in full, as record-rule-read.sh leaves it
  touch "$cs_gate/$1-read-main-compact.restore" "$cs_gate/$1-read-main-chat"
}
# session -> the boxes of the restore file closed as the tool writes them: the first carried, the rest unchecked
tick() {
  # The view rendered in a shell of its own: followed into this file, the library sets off false SC2031 notes.
  # The list of the cut that the restore file names (ww3d/playbook#727).
  local f s; f="$(sed -n 's/^List of this cut: \(.*\) - close its boxes there.*/\1/p' "$proj/.agent/state/$1-restore.md" | tr -d '\r')"
  s="${f%.md}.json"
  # shellcheck disable=SC2016 # jq text, and the arguments of bash -c expand in the inner shell
  jq '.journal += [.boxes | to_entries[] | if .key == 0
      then {box: .value.id, how: "done", ref: "ww3d/playbook#487", at: "2099-01-01T00:00:00Z", text: "issue ww3d/playbook#487",
            evidence: {ok: true, kind: "issue", ref: "ww3d/playbook#487", at: "2099-01-01T00:00:00Z"}}
      else {box: .value.id, how: "unchecked", reason: "erledigt", at: "2099-01-01T00:00:00Z", text: "ungeprueft: erledigt"} end]' \
    "$s" > "$s.t" && mv -f "$s.t" "$s" && bash -c '. "$1/lib/ticks.sh" && ticks_render "$2"' _ "$hooks" "$s" > "$f"
}
# session -> its lines of a cut; the line of a save (cut "save", ww3d/playbook#727) is checked on its own
cutline() { jq -c --arg s "$1" 'select(.session == $s and .cut != "save")' "$cuts" 2>/dev/null | tr -d '\r'; }
saveline() { jq -c --arg s "$1" 'select(.session == $s and .cut == "save")' "$cuts" 2>/dev/null | tr -d '\r'; }
# line, jq path; free: the turn end free, "freed" in a line v 2, "done" in a line v 1 (ww3d/playbook#727)
free_jq='def free: if .v == 2 then .freed else .done end; '
field() { jq -r "$free_jq$2" <<< "$1" 2>/dev/null | tr -d '\r'; }

