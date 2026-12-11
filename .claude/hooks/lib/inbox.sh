# shellcheck shell=bash
# shellcheck disable=SC2154 # ticks_state_jq comes from lib/ticks.sh, which sources this file
# Sourced by lib/ticks.sh, never run: the hook part of rc's inbox book (ww3d/playbook#750).
# rc records each input (a delivery dlv_<ULID>, a typed sentence snt_<ULID>) where it arrives; ticks.sh close settles
# it with "rc settle", and the restores take the open inputs from "rc open --seat". Nothing here blocks and nothing is
# lost without a word: without rc, or where a call fails, the lists stand as before and one line says so; a settle that
# failed waits in inbox-settle.pending for the next save or restore (rc settle is idempotent per key and kind).
# Env: TICKS_SEAT_DEADLINE (seconds per rc call, default 3).

# 137, the KILL of a timeout, counts as its 124.
inbox_rc() {
  local rc=0
  timeout "${TICKS_SEAT_DEADLINE:-3}" rc "$@" || rc=$?
  [ "$rc" -ne 137 ] || rc=124
  return "$rc"
}
# Exit 0 where this session can ask rc at all, else the reason in inbox_why.
inbox_there() {
  inbox_why=""
  [ -n "${RC_SESSION:-}" ] || { inbox_why="no rc session (RC_SESSION is not set)"; return 1; }
  command -v rc > /dev/null 2>&1 || { inbox_why="rc is not on the PATH"; return 1; }
}
inbox_is_key() { [[ $1 =~ ^(dlv|snt)_[0-9A-Za-z]+$ ]]; }
inbox_pending_file() { printf '%s/.agent/state/ticks/inbox-settle.pending' "$(ticks_project)"; }

# --- the bridge list <-> book -------------------------------------------------------------------------------------
# The transcript that holds the line with this uuid: TICKS_TRANSCRIPT, else the session's own, else one beside it (a
# carried entry of a predecessor or of the run before a revive).
inbox_transcript() { # uuid
  local f own=""
  if [ -n "${TICKS_TRANSCRIPT:-}" ]; then
    grep -qF "\"uuid\":\"$1\"" "$TICKS_TRANSCRIPT" 2>/dev/null && printf '%s' "$TICKS_TRANSCRIPT"; return
  fi
  for f in "${CLAUDE_CONFIG_DIR:-$HOME/.claude}"/projects/*/"${CLAUDE_CODE_SESSION_ID:-none}".jsonl; do
    [ -r "$f" ] && { own="$f"; break; }
  done
  [ -n "$own" ] || return 1
  grep -qF "\"uuid\":\"$1\"" "$own" && { printf '%s' "$own"; return 0; }
  f="$(grep -lF "\"uuid\":\"$1\"" "${own%/*}"/*.jsonl 2>/dev/null | head -n 1)"
  [ -n "$f" ] && printf '%s' "$f"
}
# The input text of a transcript line, as the UserPromptSubmit hook got it.
# shellcheck disable=SC2016 # jq text, not shell
inbox_text_jq='def text: (if .type == "attachment" then .attachment.prompt else .message.content end)
  | if type == "array" then [.[] | select(.type? == "text") | .text] | join("\n") else . // "" | tostring end;'
# The line with this uuid -> globals inbox_pid, inbox_hash (rc's textHash: SHA-256 over the UTF-8 text after CRLF to
# LF and trimming outside, 16 hex) and inbox_marks (the delivery numbers its text carries). A queued input has no
# promptId of its own: it has that of the turn it was typed into, the last one before it.
inbox_line() { # uuid
  local tx hit n line b64 h
  inbox_pid=""; inbox_hash=""; inbox_marks=""
  tx="$(inbox_transcript "$1")" && [ -n "$tx" ] || return 1
  hit="$(grep -n -m 1 -F "\"uuid\":\"$1\"" "$tx")" || return 1
  n="${hit%%:*}"; line="${hit#*:}"
  inbox_pid="$(printf '%s' "$line" | jq -r '.promptId // empty' | tr -d '\r')"
  [ -n "$inbox_pid" ] || inbox_pid="$(head -n "$n" "$tx" | grep -o '"promptId":"[^"]*"' | tail -n 1 | cut -d '"' -f 4)"
  # base64 on the way out of jq: the native jq of Windows would write CRLF into a plain text.
  b64="$(printf '%s' "$line" | jq -r "$inbox_text_jq"' text | gsub("\r\n"; "\n") | sub("^\\s+"; "") | sub("\\s+$"; "")
    | @base64' | tr -d '\r')"
  h="$(printf '%s' "$b64" | base64 -d | sha256sum)" || return 1
  inbox_hash="${h:0:16}"
  inbox_marks="$(printf '%s' "$b64" | base64 -d | grep -oE '\[rc-delivery: dlv_[0-9A-Za-z]+\]' | grep -oE 'dlv_[0-9A-Za-z]+')"
  return 0
}
# The journals an input may stand in, read once a run -> inbox_journal_list: this session's, then those of the earlier
# holders of its seat, the newest first. Exit 124 where rc did not answer in time.
inbox_journals_load() {
  local j rc
  [ -z "${inbox_journal_list:-}" ] || return 0
  ticks_seat
  inbox_journal_list="$RC_SESSION"
  [ -n "${ticks_seat_value:-}" ] || return 0
  j="$(inbox_rc seat history "$ticks_seat_value" --json 2>/dev/null)"; rc=$?
  [ "$rc" -ne 124 ] || { inbox_journal_list=""; return 124; }
  j="$(jq -r --arg me "$RC_SESSION" '[.holders[]?.session] | reverse | map(select(. != $me)) | .[0:20][]' <<< "$j" \
    2>/dev/null | tr -d '\r')"
  [ -z "$j" ] || inbox_journal_list+=$'\n'"$j"
}
# The sentences of one journal as "<key> <promptId> <textHash>", read once a run -> inbox_rows[session].
# Exit 1 where rc gave no journal, 124 where it did not answer in time or the run's time is up (inbox_until).
declare -gA inbox_rows=() inbox_unread=()
inbox_sentences() { # session
  local j rows rc
  [ -z "${inbox_rows[$1]+x}" ] || return 0
  [ -z "${inbox_unread[$1]+x}" ] || return 1
  [ -z "${inbox_until:-}" ] || [ "$SECONDS" -lt "$inbox_until" ] || return 124
  j="$(inbox_rc log "$1" --json 2>/dev/null)"; rc=$?
  [ "$rc" -ne 124 ] || return 124
  [ "$rc" -eq 0 ] || { inbox_unread[$1]=1; return 1; }
  rows="$(jq -r '.entries[]? | select(.kind == "input.recorded" and .data.kind == "sentence")
    | .data | "\(.key) \(.promptId // "-") \(.textHash // "-")"' <<< "$j" | tr -d '\r')" || return 1
  inbox_rows[$1]="$rows"
}
# The first line of the journals an awk program picks -> inbox_hit. Exit 1 none, 2 no journal read, 124 as above.
inbox_lookup() { # awk arguments...
  local s asked="" rc
  inbox_hit=""
  inbox_journals_load || return 124
  while IFS= read -r s; do
    inbox_sentences "$s"; rc=$?
    [ "$rc" -ne 124 ] || return 124
    [ "$rc" -eq 0 ] || continue
    asked=1
    inbox_hit="$(awk "$@" <<< "${inbox_rows[$s]}")"
    [ -z "$inbox_hit" ] || return 0
  done <<< "$inbox_journal_list"
  [ -n "$asked" ] || return 2
  return 1
}
# The snt_ key of the typed sentence at this line -> inbox_key: only the one with its promptId AND its text hash, never
# a guess (a queued sentence carries the promptId of the turn it was typed into). Exit as inbox_lookup.
inbox_key_of_uuid() { # uuid
  local rc
  inbox_key=""
  inbox_line "$1" && [ -n "$inbox_pid" ] || return 1
  # shellcheck disable=SC2016 # awk text, not shell
  inbox_lookup -v p="$inbox_pid" -v h="$inbox_hash" '$2 == p && $3 == h { print $1; exit }'; rc=$?
  inbox_key="$inbox_hit"
  return "$rc"
}
# The open box of a list that stands for an rc key: a delivery by its marker or number, a sentence by promptId and hash
# of the lines the newest 50 open sentence boxes name. Exit 1 where none does.
inbox_box_of_key() { # side list, rc key -> box id on stdout
  local id="" want="" u uuid
  case "$2" in
    dlv_*)
      id="$(jq -r --arg k "$2" "$ticks_state_jq"' with_state | [.boxes[] | select(.state == "open" and .kind == "message")]
        | ([.[] | select((.core // .title) | contains("[rc-delivery: " + $k + "]"))] + [.[] | select(.dlv == $k)])
        | first | .id // empty' < "$1" | tr -d '\r')" ;;
    *)
      inbox_there || return 1
      # shellcheck disable=SC2016 # awk text, not shell
      inbox_lookup -v k="$2" '$1 == k { print $2 " " $3; exit }' || return 1
      want="$inbox_hit"
      while IFS=$'\t' read -r u uuid; do
        [ -n "$uuid" ] && inbox_line "$uuid" && [ "$inbox_pid $inbox_hash" = "$want" ] && { id="$u"; break; }
      done <<< "$(jq -r "$ticks_state_jq"' with_state | [.boxes[]
          | select(.state == "open" and ((.kind // "") | test("^(human|open-question)$")))] | reverse | .[0:50][]
        | "\(.id)\t\(.key | ckey | tostring | split(":")[0])"' < "$1" | tr -d '\r')" ;;
  esac
  [ -n "$id" ] || return 1
  printf '%s' "$id"
}
# What a box stands for in the book, one per line: the delivery numbers of a message, "u:<uuid>" for a typed sentence,
# nothing for any other box. A message names its own delivery by the marker in its line, never one it only mentions.
inbox_specs_of_box() { # side list, box id
  local kind uuid text marks=""
  IFS=$'\t' read -r kind uuid <<< "$(jq -r --arg id "$2" "$ticks_state_jq"' .boxes[] | select(.id == $id)
    | "\(.kind // "-")\t\(.key | ckey | tostring | capture("^(?<u>[0-9a-fA-F]{8}-[0-9a-fA-F-]{27}):[0-9]+$").u // "-")"' < "$1" | tr -d '\r')"
  case "$kind" in
    human|open-question) [ "$uuid" = - ] || printf 'u:%s\n' "$uuid" ;;
    message)
      if [ "$uuid" != - ] && inbox_line "$uuid"; then marks="$inbox_marks"; fi
      if [ -z "$marks" ]; then
        text="$(jq -r --arg id "$2" '.boxes[] | select(.id == $id) | .core // .title' < "$1" | tr -d '\r')"
        marks="$(grep -oE '\[rc-delivery: dlv_[0-9A-Za-z]+\]' <<< "$text" | grep -oE 'dlv_[0-9A-Za-z]+')"
      fi
      [ -z "$marks" ] || printf '%s\n' "$marks" ;;
  esac
}
# The rc keys of a box, one per line, a typed sentence resolved to its snt_ key; none for it where rc cannot be asked.
inbox_keys_of_box() { # side list, box id
  local spec
  while IFS= read -r spec; do
    case "$spec" in
      u:*) inbox_there && inbox_key_of_uuid "${spec#u:}" && printf '%s\n' "$inbox_key" ;;
      ?*) printf '%s\n' "$spec" ;;
    esac
  done <<< "$(inbox_specs_of_box "$1" "$2")"
  return 0
}

# --- settling -----------------------------------------------------------------------------------------------------
# The kind of a settle for a close: erledigt at a commit is done, at any other carrier carried; gelesen and abgelegt
# are info; ungeprueft is no receipt (exit 1). Globals out: inbox_kind (the option of rc settle), inbox_proof.
inbox_receipt() { # how, reference
  inbox_kind=""; inbox_proof=""
  case "$1" in
    erledigt) inbox_proof="${2:-}"; if [[ $inbox_proof =~ @[0-9a-fA-F]{7,40}$ ]]; then inbox_kind=--done; else inbox_kind=--carried; fi ;;
    gelesen|abgelegt) inbox_kind=--info ;;
    weitergegeben) inbox_kind=--forwarded; inbox_proof="${2:-}" ;;
    *) return 1 ;;
  esac
}
# "erledigt" for a key no box stands for passes the check a box passes (ww3d/playbook#688): the reference resolves, is
# not older than the input and holds its key, never only its text (ww3d/playbook#734). Exit 0 it holds, 1 refused,
# 3 not checkable now; the reason in inbox_why.
# shellcheck disable=SC2154 # r_kind is set by resolve_ref in resolve.sh, which every caller sources first
inbox_check_key() { # key, reference
  local f item verdict rc text
  resolve_ref "$2" || { inbox_why="not a reference: '$2' (owner/repo#N, its URL, a comment URL, owner/repo@sha or qNNN)"; return 1; }
  f="$(hook_mktemp inbox-open)" || { inbox_why="no temp file"; return 3; }
  inbox_open_json "$f" || { rm -f "$f"; return 3; }
  item="$(jq -c --arg k "$1" 'first(.items[]? | select(.key == $k))' < "$f" | tr -d '\r')"; rm -f "$f"
  [ -n "$item" ] || { inbox_why="rc open of the seat shows no input with this key"; return 1; }
  verdict="$(resolve_core_evidence "$2" "$(printf '%s' "$item" | jq -r .at | tr -d '\r')" "$(ticks_now)")"; rc=$?
  if [ "$rc" -ne 0 ]; then
    inbox_why="$(printf '%s' "$verdict" | jq -r .why | tr -d '\r')"
    [ "$rc" -eq 3 ] || rc=1
    return "$rc"
  fi
  text="$(printf '%s' "$verdict" | jq -r .text)"
  ticks_id_found "$text" "$(jq -nc --arg k "$1" '{key: $k, dlv: $k}')" && return 0
  inbox_why="the id of the input, $1, is not in $(printf '%s' "$verdict" | jq -r .ref | tr -d '\r'): its text does not count"
  return 1
}
# One call of rc settle. Exit 0 acknowledged, or filed in rc's basket (exit 12); 2 refused for good (usage, or no such
# key in the seat's book); else 1 to try again, 124 where rc did not answer in time. The reason in inbox_why.
inbox_call() { # key, kind, proof
  local out rc
  out="$(inbox_rc settle "$1" "$2" ${3:+"$3"} 2>&1)"; rc=$?
  case "$rc" in 0|12) return 0 ;; esac
  out="${out//$'\r'/}"; inbox_why="rc settle $1 ended with exit $rc${out:+: ${out%%$'\n'*}}"
  case "$rc" in 1|4) return 2 ;; 124) return 124 ;; esac
  return 1
}
inbox_queue() { # spec, kind, proof, box
  local f; f="$(inbox_pending_file)"
  mkdir -p "${f%/*}" 2>/dev/null && printf '%s\t%s\t%s\t%s\n' "$1" "$2" "${3:--}" "${4:--}" >> "$f" 2>/dev/null \
    || echo "warning: $1 could not be kept for a later try: $f is not writable" >&2
}
# One spec (dlv_, snt_, u:<uuid>) settled. Exit as inbox_call; 2 also where rc's book holds no such sentence.
inbox_settle_spec() { # spec, kind, proof
  local key="$1"
  if [ "${1#u:}" != "$1" ]; then
    inbox_key_of_uuid "${1#u:}"
    case $? in
      0) key="$inbox_key" ;;
      2) inbox_why="rc log could not be read"; return 1 ;;
      124) inbox_why="rc log did not answer in time"; return 124 ;;
      *) inbox_why="rc holds no sentence with promptId ${inbox_pid:-unknown} and the text of the line ${1#u:}"; return 2 ;;
    esac
  fi
  inbox_call "$key" "$2" "$3"
}
# The receipt of a box just closed. Never fails the close: what could not be settled is said and kept for later.
inbox_settle_box() { # side list, box id, how, reference
  local spec specs
  inbox_receipt "$3" "${4:-}" || return 0
  specs="$(inbox_specs_of_box "$1" "$2")"
  [ -n "$specs" ] || return 0
  if ! inbox_there; then
    echo "warning: $2 is closed in the list only, not in rc's inbox book: $inbox_why" >&2
    [ -n "${RC_SESSION:-}" ] || return 0
    while IFS= read -r spec; do inbox_queue "$spec" "$inbox_kind" "$inbox_proof" "$2"; done <<< "$specs"
    return 0
  fi
  while IFS= read -r spec; do
    inbox_settle_spec "$spec" "$inbox_kind" "$inbox_proof"
    case $? in
      0) ;;
      2) echo "warning: $2 is closed in the list only: $inbox_why" >&2 ;;
      *) inbox_queue "$spec" "$inbox_kind" "$inbox_proof" "$2"
         echo "warning: $2 is closed in the list; $inbox_why - tried again at the next save or restore" >&2 ;;
    esac
  done <<< "$specs"
}
# What a build of a list closed on its own with proof, queued for rc: found at a carrier carried, answered by rc answer
# or send done at the box's carrier (rc takes no msg_ as proof). Nothing else is a receipt: the build cannot tell a
# notice from an order.
# shellcheck disable=SC2016 # jq text, not shell
inbox_closed_jq='(reduce .boxes[] as $b ({}; .[$b.id] = ($b.carriers // [])[0])) as $at
  | .journal[] | select(.seq > $from and .by == "tool" and .how == "done")
  | if .evidence.kind == "carrier" then [.box, "--carried", .ref]
    elif .evidence.kind == "settled" and (.evidence.ref | test("^rc (answer|send) ")) and $at[.box] != null
    then [.box, "--done", $at[.box]]
    else empty end | @tsv'
inbox_queue_closed() { # side list, the newest journal seq before the build
  local id kind proof spec
  [ -n "${RC_SESSION:-}" ] || return 0
  while IFS=$'\t' read -r id kind proof; do
    [ -n "$id" ] || continue
    while IFS= read -r spec; do [ -z "$spec" ] || inbox_queue "$spec" "$kind" "$proof" "$id"; done \
      <<< "$(inbox_specs_of_box "$1" "$id")"
  done <<< "$(jq -r --argjson from "$2" "$inbox_closed_jq" < "$1" | tr -d '\r')"
}
# The waiting settles, at most 20 and TICKS_INBOX_BUDGET_S seconds a run (default 5, plus at most one call's deadline);
# seat, seat history and each journal are asked once a run. What is to be tried again stays in the file, and after a
# call rc did not answer in time the rest waits unasked. Warnings on stderr. Safe under a list lock: the caller's lock
# is kept.
inbox_flush() {
  local f spec kind proof box left n=0 dead="" held="${ticks_locked:-}"
  f="$(inbox_pending_file)"; [ -s "$f" ] || return 0
  inbox_there || { echo "warning: $(grep -c . "$f") settles still wait for rc: $inbox_why" >&2; return 0; }
  ticks_lock "$f" || { ticks_locked="$held"; return 0; }
  left="$f.left"
  inbox_until=$((SECONDS + ${TICKS_INBOX_BUDGET_S:-5}))
  if : > "$left"; then
    inbox_why="the time of this run is up"
    while IFS=$'\t' read -r spec kind proof box; do
      [ -n "$spec" ] || continue
      n=$((n + 1))
      if [ -z "$dead" ] && [ "$n" -le 20 ] && [ "$SECONDS" -lt "$inbox_until" ]; then
        [ "$proof" != - ] || proof=""
        inbox_settle_spec "$spec" "$kind" "$proof"
        case $? in
          0) continue ;;
          2) echo "warning: a settle of ${box:--} is dropped, it stays open in rc: $inbox_why" >&2; continue ;;
          124) dead=1 ;;
        esac
      fi
      printf '%s\t%s\t%s\t%s\n' "$spec" "$kind" "${proof:--}" "${box:--}" >> "$left"
    done < "$f"
    [ ! -s "$left" ] || echo "warning: $(grep -c . "$left") settles still wait for rc: $inbox_why" >&2
    if [ -s "$left" ]; then mv -f "$left" "$f"; else rm -f "$left" "$f"; fi
  fi
  inbox_until=""
  ticks_unlock; ticks_locked="$held"
}

# --- the open inputs for a restore --------------------------------------------------------------------------------
# rc open of the session's seat as JSON into the file. Exit 1 where rc gave none, the reason in inbox_why.
inbox_open_json() { # out file
  local rc
  inbox_there || return 1
  ticks_seat
  inbox_rc open ${ticks_seat_value:+--seat "$ticks_seat_value"} --json --max-bytes 0 > "$1" 2>/dev/null; rc=$?
  if [ "$rc" -ne 0 ] || ! jq -e '.open | type == "number"' < "$1" > /dev/null 2>&1; then
    rm -f "$1"; inbox_why="rc open ended with exit $rc"; return 1
  fi
}
inbox_close_line="Close one with: bash .claude/hooks/ticks.sh close <key> erledigt <reference> | gelesen <sentence> | abgelegt <reason> | weitergegeben <seat>"
# The open inputs as text for a start without a restore file -> global inbox_open_out, empty where none is open.
# Exit 1 as above.
# shellcheck disable=SC2034 # inbox_open_out is read by the callers
inbox_open_text() {
  local out rc
  inbox_open_out=""
  inbox_there || return 1
  ticks_seat
  out="$(inbox_rc open ${ticks_seat_value:+--seat "$ticks_seat_value"} 2>/dev/null)"; rc=$?
  [ "$rc" -eq 0 ] || { inbox_why="rc open ended with exit $rc"; return 1; }
  out="${out//$'\r'/}"
  [[ ${out%%$'\n'*} == *": 0 open"* ]] && return 0
  inbox_open_out="Open inputs of rc's inbox book (rc open):"$'\n'"$out"$'\n'"$inbox_close_line"
}

# shellcheck source=SCRIPTDIR/inbox-wake.sh
. "${BASH_SOURCE[0]%/*}/inbox-wake.sh"
