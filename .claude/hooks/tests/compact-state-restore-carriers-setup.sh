# shellcheck shell=bash
# Shared setup of the compact-state-restore-carriers sections under cases/, sourced after harness.sh: the project and
# forge, the restore call, the carrier ww3d/demo#7 and the transcript of a session that only read it.
# shellcheck disable=SC2154 # fix, forge, forge_bin, cs_tmp and restore_cs come from harness.sh
# shellcheck disable=SC2034 # the variables below are read by the section files that source this one

proj="$fix/cr-proj"; mkdir -p "$proj"
use_forge "$fix/cr-forge"
# The restore matches only against the carrier text the last save left in ticks/<session>/carriers.txt, never the
# forge (ww3d/playbook#750, decision 3): where a case sets the state by hand (cs_state), the stand-in writes that file
# from the forge's bodies of the state's carriers, as the save would have; a file a real save wrote stays.
cr_carriers() { # project root, session
  local t="$1/.agent/state/ticks/$2/carriers.txt" sep='@@carrier-test' c k
  grep -q '^# carriers.txt of session-state.sh save' "$t" 2>/dev/null && return 0
  mkdir -p "${t%/*}"
  { printf '# carriers.txt of the test stand-in\n# carriers: %s\n# separator: %s\n' \
      "$(jq -r '.carriers | join(" ")' "$1/.agent/state/$2.json" 2>/dev/null | tr -d '\r')" "$sep"
    for c in $(jq -r '.carriers[]?' "$1/.agent/state/$2.json" 2>/dev/null | tr -d '\r'); do
      k="${c//\//_}"; k="${k/\#/_}"
      [ -r "$forge/$k.md" ] || continue
      printf '%s %s\t%s\n' "$sep" "$k" "$c"; cat "$forge/$k.md"
    done; } > "$t"
}
cr_run() { # session, transcript -> the whole stand (restore-all.md, its eight sections) in global f
  cr_carriers "$proj" "$1"
  restore_event "$1" "$2" | PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
    "$BASH" "$restore_cs" >/dev/null 2>&1
  f="$(cs_afile "$1" "$proj")"
}
since() { printf '%s\n' "$2" > "$forge/since-$1.json"; }       # owner_repo, JSON array of issues
comments() { printf '%s\n' "$2" > "$forge/comments-$1.json"; } # owner_repo_N, JSON array of comments

body ww3d_demo_7 '## Open points
- [ ] Bitte trage den Export Seidenreiher in den Traeger ein.
- [ ] Ich trage den Export Seidenreiher heute ein.'
tr_="$fix/cr3.jsonl"; fresh
{
  said 'Gesichert.'
  TX_TS=2026-11-12T11:40:00.000Z call toolu_r1 mcp__github__issue_read '{"owner":"ww3d","repo":"demo","issue_number":7}'
  TX_TS=2026-11-12T11:40:00.000Z result toolu_r1 'body'
} > "$tr_"
