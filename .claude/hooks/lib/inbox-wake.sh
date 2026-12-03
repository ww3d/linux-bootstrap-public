# shellcheck shell=bash
# shellcheck disable=SC2154 # inbox_why, inbox_rows and inbox_journal_list come from lib/inbox.sh, the sourcing file
# Sourced by lib/inbox.sh, never run (ww3d/playbook#750).

# --- wake-ups already in the book ----------------------------------------------------------------------------------
# rc holds no wake-up as a sentence any more, but those it held stay open. Once per project:
# every open sentence of the seat whose transcript line says turnOrigin "scheduled" (same promptId and text hash) is
# settled as info; anything else stays. Done only when every journal and settle answered within the time, else the next
# save or start goes on. Env: TICKS_INBOX_WAKE_S (seconds for it, default 20).
inbox_wakeup_lines() { # transcript -> "<promptId> <textHash>" per wake-up line
  local pid b64 h
  local -A seen=()
  grep -F '"turnOrigin":"scheduled"' "$1" 2>/dev/null \
    | jq -rR "$inbox_text_jq"' fromjson? | select(.type == "user" and .turnOrigin == "scheduled")
        | "\(.promptId // "-") \(text | gsub("\r\n"; "\n") | sub("^\\s+"; "") | sub("\\s+$"; "") | @base64)"' \
    | tr -d '\r' | while read -r pid b64; do
      [ -n "$b64" ] || continue
      # One wake-up text comes every hour: it is hashed once.
      [ -n "${seen[$b64]+x}" ] || { h="$(printf '%s' "$b64" | base64 -d | sha256sum)"; seen[$b64]="${h:0:16}"; }
      printf '%s %s\n' "$pid" "${seen[$b64]}"
    done
}
inbox_close_wakeups() {
  local mark open keys s j p wakes k n=0 rest="" rc
  mark="$(ticks_project)/.agent/state/ticks/inbox-wakeups.done"
  [ ! -e "$mark" ] || return 0
  inbox_there || return 0
  mkdir -p "${mark%/*}" 2>/dev/null || return 0
  open="$mark.open"
  inbox_open_json "$open" || { echo "warning: the wake-ups in rc's book are looked at later: $inbox_why" >&2; return 0; }
  keys="$(jq -r '.items[]? | select(.kind == "sentence") | .key' < "$open" | tr -d '\r')"
  rm -f "$open"
  [ -n "$keys" ] || { : > "$mark"; return 0; }
  inbox_until=$((SECONDS + ${TICKS_INBOX_WAKE_S:-20}))
  inbox_journals_load || rest=1
  while IFS= read -r s; do
    if [ -z "$s" ] || [ -n "$rest" ]; then break; fi
    inbox_sentences "$s"; rc=$?
    [ "$rc" -ne 124 ] || { rest=1; break; }
    [ "$rc" -eq 0 ] || { rest=1; continue; }
    j="$(awk -v keys="$keys" 'BEGIN { n = split(keys, a, "\n"); for (i = 1; i <= n; i++) open[a[i]] = 1 }
      $1 in open { print $1, $2, $3 }' <<< "${inbox_rows[$s]}")"
    [ -n "$j" ] || continue
    wakes="$(inbox_rc show "$s" --json 2>/dev/null)" || { rest=1; continue; }
    wakes="$(jq -r '.session.session.runs[]?.transcriptPath // empty' <<< "$wakes" | tr -d '\r' | sort -u \
      | while IFS= read -r p; do [ ! -r "$p" ] || inbox_wakeup_lines "$p"; done)"
    [ -n "$wakes" ] || continue
    while IFS= read -r k <&3; do
      [ -n "$k" ] || continue
      [ "$SECONDS" -lt "$inbox_until" ] || { rest=1; break; }
      inbox_call "$k" --info ""; rc=$?
      case "$rc" in 0) n=$((n + 1)) ;; 2) echo "warning: $inbox_why" >&2 ;; *) rest=1; break ;; esac
    # Both lists on one stdin, a \001 line between: a native awk cannot open a process substitution's /proc path.
    done 3<<< "$(printf '%s\n\001\n%s\n' "$wakes" "$j" \
      | awk '$0 == "\001" { rows = 1; next } !rows { w[$0] = 1; next } ($2 " " $3) in w { print $1 }')"
  done <<< "${inbox_journal_list:-}"
  inbox_until=""
  [ "$n" -eq 0 ] || echo "$n wake-ups in rc's inbox book settled as info" >&2
  if [ -n "$rest" ]; then echo "warning: wake-ups in rc's inbox book are left for the next save or start" >&2
  else : > "$mark"; fi
}
