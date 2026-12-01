#!/usr/bin/env bash
#
# PreCompact hook - saves which rule files the main thread read before this compaction. Generic,
# byte-identical across consumers.
#
# Only this moment still sees the read record: on the SessionStart that follows the compaction,
# read-confirm.sh deletes the session's read markers, and hooks of one event run in no fixed
# order, so restore-compact-state.sh cannot count on finding them. This hook copies them:
#
#   <the temp folder>/claude-rule-gate/<session>-compact-rules
#     lines=<n>          the transcript's line count now, where the part before this compaction ends
#     <path>             one line per file read in full, relative to the project root; a skill
#                        reference no file matches keeps its marker name, so no read drops silently
#
# The name does not start with "<session>-read-", so read-confirm.sh leaves it; the restore uses it
# once and removes it, the weekly sweep of that folder any left over. It is a copy for
# restore-compact-state.sh, no carrier. A sub-agent's
# reads are left out: its context is not the one being compacted.
#
# A sub-agent's compaction (lib/compaction.sh) writes nothing and says nothing.
#
# Fail-open: bash builtins plus wc and sed, jq only in lib/compaction.sh. Whatever goes wrong, the hook writes
# what it can and exits 0 - a compaction never waits on it.
#
# Stdin:  the PreCompact event JSON. Stdout: the instruction for the summary (end of file).
set -uo pipefail

# shellcheck source=SCRIPTDIR/lib/stdin.sh
. "${BASH_SOURCE[0]%/*}/lib/stdin.sh" 2>/dev/null || read_hook_payload() { hook_input=""; [ -t 0 ] || hook_input="$(cat)" || true; }
read_hook_payload
input="$hook_input"

field() { # key -> global val, the first string value of "key" in the raw payload
  local re="\"$1\"[[:space:]]*:[[:space:]]*\"([^\"]*)\""
  val=""
  if [[ $input =~ $re ]]; then val="${BASH_REMATCH[1]}"; fi
}

# Known token shapes, masked in every file the compaction hooks write (restore-compact-state.sh
# uses the same expression); a path or a transcript line can carry one.
mask() {
  sed -E \
    -e 's/(gh[pousr]_)[A-Za-z0-9]{20,}/\1[masked]/g' \
    -e 's/github_pat_[A-Za-z0-9_]{20,}/github_pat_[masked]/g' \
    -e 's/(sk-(ant-)?)[A-Za-z0-9_-]{20,}/\1[masked]/g' \
    -e 's/(xox[abprs]-)[A-Za-z0-9-]{10,}/\1[masked]/g' \
    -e 's/AKIA[0-9A-Z]{16}/AKIA[masked]/g' \
    -e 's/(glpat-)[A-Za-z0-9_-]{20,}/\1[masked]/g' \
    -e 's/([Bb][Ee][Aa][Rr][Ee][Rr][[:space:]]+)[A-Za-z0-9._~+\/=-]{20,}/\1[masked]/g'
}

field session_id; session="$val"
[[ $session =~ ^[A-Za-z0-9_-]+$ ]] || exit 0
field transcript_path; transcript="${val//\\\\//}"
root="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$root" ]; then field cwd; root="${val//\\\\//}"; fi
root="${root%/}"

# shellcheck source=SCRIPTDIR/lib/tempdir.sh
. "${BASH_SOURCE[0]%/*}/lib/tempdir.sh" 2>/dev/null && hook_tmpdir || exit 0
gate_dir="$hook_tmp/claude-rule-gate"
{ [ -d "$gate_dir" ] || mkdir -p "$gate_dir"; } 2>/dev/null || exit 0
# shellcheck source=SCRIPTDIR/lib/compaction.sh
if . "${BASH_SOURCE[0]%/*}/lib/compaction.sh" 2>/dev/null; then
  field model; compaction_owner "$session" "$transcript" "$val" "$gate_dir"
  [ "$compaction_by" != helper ] || exit 0
fi

lines=0
if [ -n "$transcript" ] && [ -r "$transcript" ]; then
  # wc, not a read loop: bash reads a line byte by byte, and a transcript runs to megabytes.
  lines="$(wc -l < "$transcript" 2>/dev/null | tr -d ' ')" || lines=0
  [[ $lines =~ ^[0-9]+$ ]] || lines=0
fi

# A marker name back to its file; a skill reference is ambiguous at the hyphen between skill and
# file name, so the split that names an existing file wins.
resolve() { # marker name -> global rel ("" when none)
  local name="$1" rest skill f i
  rel=""
  case "$name" in
    core.agents) rel="AGENTS.md" ;;
    core.claude) rel="CLAUDE.md" ;;
    core.audit.*) rel="docs/audit/state-${name#core.audit.}.md" ;;
    local-*) rel=".agents/rules/local/${name#local-}.md" ;;
    skill-*)
      rest="${name#skill-}"
      for ((i = 1; i < ${#rest}; i++)); do
        [ "${rest:i:1}" = - ] || continue
        skill="${rest:0:i}"; f="${rest:i+1}"
        if [ -e "$root/.claude/skills/$skill/reference/$f.md" ]; then rel=".claude/skills/$skill/reference/$f.md"; return; fi
      done
      # No split names a file (a root other than the project's): the marker itself still says which.
      rel="skill reference $rest (marker name, no file found under $root/.claude/skills)" ;;
    *) rel=".agents/rules/$name.md" ;;
  esac
}

out="lines=$lines"
prefix="${gate_dir}/${session}-read-main-"
for m in "$prefix"*; do
  [ -e "$m" ] || continue
  # The lock's own markers and the gapless-read state of record-rule-read.sh name no rule file.
  case "${m#"$prefix"}" in compact.*|*.upto) continue ;; esac
  resolve "${m#"$prefix"}"
  [ -z "$rel" ] || out="$out"$'\n'"$rel"
done

printf '%s\n' "$out" | mask > "${gate_dir}/${session}-compact-rules" 2>/dev/null || true

# The compaction ends the reminder's run.
rm -f "${gate_dir}/${session}-remind-sent" "${gate_dir}/${session}-remind-mark" "${gate_dir}/${session}-remind-state" \
  "${gate_dir}/${session}-remind-pend" 2>/dev/null || true

# The instruction for the summary (ww3d/playbook#487, #727): stdout of a PreCompact hook with exit 0 is added to the
# summary's instructions, up to 10,000 characters a hook. It names the last save (session-state.sh save) and every
# open entry with a duty by its key and the first 80 characters of its text, newest first, and the number of own
# sentences.
state_json="$root/.agent/state/$session.json"; state_list="$root/.agent/state/$session-save.md"
check="keine Sicherung (session-state.sh save) in dieser Session"
if [ -r "$state_json" ]; then
  body="$(<"$state_json")"
  re='"checkLine"[[:space:]]*:[[:space:]]*"([^"]*)"'
  [[ $body =~ $re ]] && check="${BASH_REMATCH[1]}"
fi
cut_view=""
# shellcheck source=SCRIPTDIR/lib/ticks.sh
if command -v jq >/dev/null 2>&1 && . "${BASH_SOURCE[0]%/*}/lib/ticks.sh" 2>/dev/null; then
  cut_view="$(CLAUDE_PROJECT_DIR="$root" cutlist_latest "$session")"
fi
say="Anweisung fuer die Zusammenfassung: Behalte woertlich jede offene Frage an den Menschen und jeden offenen Eintrag ohne Traeger (die offenen Kaesten unten); eigene Saetze tragen keine Pflicht und stehen dort nur als Zahl. Nenne die Check-Zeile der letzten Sicherung: $check. Nenne den aktuellen Schritt. Nenne den Aufruf fuer das naechste SICHERN woertlich: bash .claude/hooks/session-state.sh save --transcript '$transcript' --session $session. Dateien: Zustand $state_json, Arbeitsliste $state_list${cut_view:+, Liste des letzten Schnitts $cut_view}."
if [ -n "$cut_view" ]; then
  # The entries with a duty, each key once, newest first, as ticks.sh count and pending read them; own sentences as
  # their number only (ww3d/playbook#750, decision 4).
  ledger="$(CLAUDE_PROJECT_DIR="$root" ticks_ledger "$session" 2>/dev/null)" || ledger='{}'
  left=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    if [ "$left" -gt 0 ] || [ $((${#say} + ${#line} + 60)) -ge 9800 ]; then left=$((left + 1)); continue; fi
    say="$say"$'\n'"$line"
  done <<< "$(jq -r '[.[] | select(.state == "open" and (.own | not) and .old == null)] | sort_by((.at // ""), (.id | ltrimstr("K") | tonumber? // 0))
    | reverse[] | "- \(.key) \(.text | .[0:80])"' <<< "$ledger" 2>/dev/null | tr -d '\r')"
  [ "$left" -eq 0 ] || say="$say"$'\n'"(weitere $left offene Kaesten: bash .claude/hooks/ticks.sh pending)"
  own="$(jq '[.[] | select(.state == "open" and .own)] | length' <<< "$ledger" 2>/dev/null | tr -d '\r')"
  [ "${own:-0}" = 0 ] || say="$say"$'\n'"($own eigene Saetze offen, ohne Pflicht: bash .claude/hooks/ticks.sh pending --own)"
  old_n="$(jq '[.[] | select(.state == "open" and .old != null)] | length' <<< "$ledger" 2>/dev/null | tr -d '\r')"
  [ "${old_n:-0}" = 0 ] || say="$say"$'\n'"($old_n alt offen, ohne Pflicht: bash .claude/hooks/ticks.sh pending --old)"
fi
printf '%s\n' "$say" | mask
# The last step, after the instruction is out: restore-compact-state.sh misses this line where the hook broke off
# before it (ww3d/playbook#672, decision 5).
printf 'instructed=1\n' >> "${gate_dir}/${session}-compact-rules" 2>/dev/null || true
exit 0
