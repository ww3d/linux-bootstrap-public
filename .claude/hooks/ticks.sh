#!/usr/bin/env bash
#
# The tick tool: a list whose boxes only this tool closes, each closing checked against the server, and the guard
# that warns at a turn end while a registered list has a box open (ww3d/playbook#688, decision log
# docs/decisions/2026-11-21T0002Z-playbook-688-tick-guard-decisions.md). A command the session runs, and the guard
# pb hook stop calls; no hook of its own. Generic: it names no repository and no machine.
#
# Usage:  bash ticks.sh open <list.md> <spec.json>
#         bash ticks.sh close <id> erledigt <reference> [--list <list.md>]
#         bash ticks.sh close <id> gelesen <change ids> <sentence why nothing is to do> [--list <list.md>]
#         bash ticks.sh close <id> ungeprueft <reason> [--list <list.md>]
#         bash ticks.sh close <id> weitergegeben <seat> [--list <list.md>]
#         bash ticks.sh close <rc key> erledigt <reference> | gelesen <sentence>
#                                 | abgelegt <reason> | weitergegeben <seat>
#         bash ticks.sh check [<list.md>]   (exit 3 when a source was not reachable)
#         bash ticks.sh guard [--list <list.md>]
#         bash ticks.sh count [--own | --old] [--session <id>]
#         bash ticks.sh pending [--own | --old] [--limit <n>] [--offset <n>] [--session <id>]
#         bash ticks.sh sample --expired [<n>] [--session <id>]
#         bash ticks.sh legacy-check <list.md> [--at <UTC>]
#   open          a new list from a spec (lib/ticks.sh, ticks_open); registered for the guard while a box is open
#   count         the one number "open" of a session: its open entries, each key once; own sentences (promise,
#                 done, decision, revoke) carry no duty and count only with --own (ww3d/playbook#750); inputs open
#                 through three cuts that no stage closed ("old open") carry none either and count only with --old
#   pending       the same entries, one line each, newest first: <id> <short id> <kind> <UTC> <text, at most 140 bytes>;
#                 the short id (in-XXXXXXXX) at a carrier closes the entry at the next save
#   sample        n random lines of the session's expired.md (default 20): key, UTC, kind and text, for the weekly
#                 sample of what expired
#   --session     default: CLAUDE_CODE_SESSION_ID
#   close         the only way to close a box; at most three per tool call of the session or a helper; the ref is
#                 owner/repo#N, its URL, a comment URL, owner/repo@sha or qNNN
#                 close and check of an older list go to the newest one (cutlist_redirect in lib/cutlist.sh)
#                 a closed input is settled in rc's inbox book (rc settle, lib/inbox.sh): erledigt at a commit as done,
#                 at any other carrier as carried, gelesen and abgelegt as info, weitergegeben as forwarded; without rc
#                 or where it fails, the list closes with a warning and the settle is tried again at save and restore.
#                 What a save closes itself is settled too: found at a carrier (carried), answered by rc (done)
#                 <rc key> is a dlv_ or snt_ of rc open: its box closes with it, without one rc settles alone;
#                 erledigt then needs a reference that holds the key or the input's text (exit 3: not checkable now)
#   check         evidence edited or deleted after the tick, and comments of others the own account edited or
#                 deleted at a carrier, reopen their box
#   guard         the Stop check: one warning line while a registered list has an open box, never a block
#                 (ww3d/playbook#734), else nothing; with --list the number of open boxes of that list; bare as a
#                 Stop hook it takes session and stop_hook_active from the payload
#   legacy-check  a list in the old "- [x] <box> -> <evidence>" form against the same rules
#   --at          the time of that list (YYYY-MM-DDTHHMMZ), before the one in its name
#   --list        the list when more than one is registered; default: the one registered list
# Exit:   0 done, 1 refused or open, 2 usage or unreadable, 3 a box set to "[u] nicht pruefbar", or close <rc key>
#         erledigt of a key without a box that cannot be checked now (no box changes).
# Env:    TICKS_NOW (the clock, ISO), TICKS_TIMEOUT (seconds per forge or channel call, default 20),
#         TICKS_STOP_ACTIVE (true on the second stop of a turn), TICKS_SESSION (the guard skips save lists and
#         restore files of other sessions), TICKS_WARNED (the counts of the guard's last warning; same counts: silent),
#         TICKS_PLAIN (the guard prints its bare line instead of the JSON),
#         PLAYBOOK_CARRIER_TEXT_CMD (the channel: status qNNN),
#         TICKS_LOCK_WAIT (seconds to wait for a list another call holds, default 120),
#         TICKS_REPLACE_RETRY (tries and pause in seconds when a reader holds the list under Windows, default 20:0.25),
#         CLAUDE_PID (the agent host: the cap of close counts per process it started for the tool call),
#         TICKS_TRANSCRIPT (the session transcript; the cap's fallback where that process cannot be told),
#         TICKS_IMPL (bash: open, check, count, pending, sample, guard and legacy-check run in this script,
#           else in pb ticks, ww3d/playbook#734),
#         TICKS_PB_BIN (the folder of the checked-in programs those commands start; default PLAYBOOK_PB_BIN, else bin/).
set -uo pipefail

here="${BASH_SOURCE[0]%/*}"
# The reading commands run in pb (ww3d/playbook#734, step 6b2): the first act hands them to `pb ticks`. TICKS_IMPL=bash
# keeps the bash original for every command; where no pb stands beside the hooks, the original runs as well.
if [ "${TICKS_IMPL:-}" != bash ]; then
  case "${1:-}" in
    open | check | count | pending | sample | guard | legacy-check)
      # The shell's pid is the owner of the lock the command takes: a script's kill -0 finds it there.
      export PB_SHELL_PID="$$"
      # shellcheck source=SCRIPTDIR/lib/pb-copy.sh
      . "$here/lib/pb-copy.sh"
      pb_copy_paths "${TICKS_PB_BIN:-${PLAYBOOK_PB_BIN:-$here/bin}}"
      # The program of this checkout, as in instance/hour-list.sh: the session's copy may be an older one without
      # these commands.
      # shellcheck disable=SC2154 # pb_source is set by pb_copy_paths
      if [ -f "$pb_source" ]; then
        # Git Bash would hand pb /d/x as D:/x, and pb would print and register another spelling than this script: it
        # gets the words and PWD as typed, and the mounts only Git Bash knows (/tmp) to open files under them.
        if command -v cygpath >/dev/null 2>&1 && [ -r /proc/mounts ]; then
          PB_MOUNTS=""
          while read -r folder point _; do
            case "$point" in
              /[A-Za-z]) ;;
              /*) PB_MOUNTS+="${folder//\\040/ }"$'\t'"$point"$'\n' ;;
            esac
          done < /proc/mounts
          export PB_MOUNTS
        fi
        export MSYS2_ARG_CONV_EXCL='*' MSYS2_ENV_CONV_EXCL='PWD;PB_MOUNTS'
        exec "$pb_source" ticks "$@"
      fi ;;
  esac
fi

# shellcheck source=SCRIPTDIR/lib/resolve.sh
. "$here/lib/resolve.sh"
# shellcheck source=SCRIPTDIR/lib/ticks.sh
. "$here/lib/ticks.sh"

# The header from line 8 up to the first command, so a longer header needs no new line number.
usage() { sed -n '8,/^set /s/^# \{0,1\}//p' "$0"; }

# The one registered list, when no --list names one; a list registered under two spellings of its path is one.
pick_list() {
  local reg f v found=()
  reg="$(ticks_registry)"
  for f in "$reg"/*; do
    [ -f "$f" ] || continue
    v="$(ticks_canon "$(head -n 1 "$f" | tr -d '\r')")"
    case " ${found[*]} " in *" $v "*) ;; *) found+=("$v") ;; esac
  done
  case "${#found[@]}" in
    1) printf '%s' "${found[0]}" ;;
    0) echo "no registered list: name it with --list <list.md>" >&2; return 2 ;;
    *) echo "several lists registered, name one with --list: ${found[*]}" >&2; return 2 ;;
  esac
}

cmd="${1:-}"; [ $# -gt 0 ] && shift
list=""; args=(); at=(); own=""; limit=""; offset=0; session="${CLAUDE_CODE_SESSION_ID:-}"
counting=""; case "$cmd" in count|pending|sample) counting=1 ;; esac
while [ $# -gt 0 ]; do
  case "$1" in
    --list) list="${2:-}"; shift 2 || { usage >&2; exit 2; } ;;
    # Only count and pending know these: elsewhere they stay words, of a reason for one. One of them at a time.
    --own|--old)
      if [ -z "$counting" ] || [ "$cmd" = sample ]; then args+=("$1"); shift; continue; fi
      m="${1#--}"; [ "$m" != own ] || m=1
      [ -z "$own" ] || [ "$own" = "$m" ] || { usage >&2; exit 2; }
      own="$m"; shift ;;
    --session|--limit|--offset)
      if [ -z "$counting" ]; then args+=("$1"); shift; continue; fi
      case "$1" in --session) session="${2:-}" ;; --limit) limit="${2:-}" ;; --offset) offset="${2:-}" ;; esac
      shift 2 || { usage >&2; exit 2; } ;;
    # Only legacy-check knows --at: elsewhere it stays a word, of a reason for one.
    --at) if [ "$cmd" != legacy-check ]; then args+=("$1"); shift; else at=("${2:-}"); shift 2 || { usage >&2; exit 2; }; fi ;;
    *) args+=("$1"); shift ;;
  esac
done
# A read file of a cut (<session>-save.md, <session>-restore.md) stands for the list it names.
if [ -n "$list" ] && [ -f "$list" ]; then cut_list="$(cutlist_of "$list")"; [ -z "$cut_list" ] || list="$cut_list"; fi

trap 'ticks_unlock; resolve_cleanup 2>/dev/null' EXIT
# The list by its absolute path: the guard finds it from any folder; one writer at a time.
locked() { list="$(ticks_abs "$list")"; ticks_lock "$(ticks_side "$list")" || exit 2; }

case "$cmd" in
  open)
    [ ${#args[@]} -eq 2 ] || { usage >&2; exit 2; }
    list="${args[0]}"; locked
    ticks_open "$list" "${args[1]}" ;;
  close)
    [ ${#args[@]} -ge 3 ] || { usage >&2; exit 2; }
    # A key of rc open: the box of the session's list that stands for it, else the book alone.
    # shellcheck disable=SC2154 # inbox_why, inbox_kind and inbox_proof are set by lib/inbox.sh
    if inbox_is_key "${args[0]}"; then
      key="${args[0]}"
      [ -n "$list" ] || list="$(cutlist_latest "$session")"
      box=""; [ -z "$list" ] || box="$(inbox_box_of_key "$(ticks_side "$(ticks_abs "$list")")" "$key")"
      if [ -z "$box" ]; then
        inbox_receipt "${args[1]}" "${args[*]:2}" || { echo "how: erledigt, gelesen, abgelegt or weitergegeben" >&2; exit 2; }
        inbox_there || { echo "refused: $key stays open: $inbox_why" >&2; exit 1; }
        if [ "${args[1]}" = erledigt ]; then
          [ ${#args[@]} -eq 3 ] || { echo "usage: close <rc key> erledigt <reference>" >&2; exit 2; }
          inbox_check_key "$key" "${args[2]}"; rc=$?
          [ "$rc" -eq 0 ] || { echo "refused: $key stays open: $inbox_why" >&2; exit "$rc"; }
        fi
        inbox_call "$key" "$inbox_kind" "$inbox_proof" || { echo "refused: $key stays open: $inbox_why" >&2; exit 1; }
        echo "$key settled in rc (${inbox_kind#--}); no box of a list stands for it"; exit 0
      fi
      args[0]="$box"
      # By its rc key nobody knows the box's change ids: the tool names them.
      [ "${args[1]}" != gelesen ] || args=("$box" gelesen "$(jq -r --arg id "$box" '[.boxes[] | select(.id == $id)
        | .changes[]?.id] | join(",")' < "$(ticks_side "$(ticks_abs "$list")")" | tr -d '\r')" "${args[@]:2}")
    fi
    [ -n "$list" ] || list="$(pick_list)" || exit 2
    list="$(ticks_abs "$list")"
    cutlist_redirect "$list" "${args[0]}"; rc=$?
    [ "$rc" -eq 0 ] || exit "$((rc == 3 ? 0 : rc))"
    # shellcheck disable=SC2154 # set by cutlist_redirect (lib/cutlist.sh)
    if [ "$cutlist_to_id" != "${args[0]}" ]; then
      # The change ids of "gelesen" carry the box id; the tool call is still named by the id it was typed with.
      [ "${args[1]}" != gelesen ] || args[2]="${args[2]//"${args[0]}."/"$cutlist_to_id."}"
      export TICKS_NAMED_ID="${args[0]}"; args[0]="$cutlist_to_id"
    fi
    # shellcheck disable=SC2154 # set by cutlist_redirect (lib/cutlist.sh)
    list="$cutlist_to"; locked
    ticks_close "$list" "${args[@]}"; rc=$?
    if [ "$rc" -eq 0 ] && [ "${args[1]}" != weitergegeben ]; then
      ticks_unlock
      inbox_settle_box "$(ticks_side "$list")" "${args[0]}" "${args[1]}" "${args[2]:-}"
    fi
    exit "$rc" ;;
  check)
    [ -n "$list" ] || list="${args[0]:-}"
    [ -n "$list" ] || list="$(pick_list)" || exit 2
    cutlist_redirect "$(ticks_abs "$list")" "" || exit $?
    # shellcheck disable=SC2154 # set by cutlist_redirect (lib/cutlist.sh)
    list="$cutlist_to"; locked
    ticks_check "$list" ;;
  guard)
    # --list is a script's call, not the hook's: it reads nothing, so an open stdin cannot hold it.
    if [ -n "$list" ]; then ticks_guard_count "$(ticks_abs "$list")"; exit; fi
    payload=""; [ -t 0 ] || payload="$(cat)"
    # Called bare as a Stop hook (managed-settings.json, instance/README.md), not by the turn end's check, which sets
    # TICKS_WARNED: the payload names the session, so the same counts stay silent here too (ww3d/playbook#734).
    if [ -z "${TICKS_WARNED+x}" ] && [ -n "$payload" ]; then
      # Where that check is registered (pb hook stop, or require-receipt.sh), it carries the warning; a second hook
      # would say it twice.
      grep -qs 'require-receipt\.sh' "$(ticks_project)/.claude/settings.json" && exit 0
      jq -e 'any(.hooks.Stop[]?.hooks[]?; .args == ["hook", "stop"] and (.command | strings | test("/pb(\\.exe)?$")))' \
        "$(ticks_project)/.claude/settings.json" > /dev/null 2>&1 && exit 0
      if [[ $payload =~ \"session_id\"[[:space:]]*:[[:space:]]*\"([A-Za-z0-9_-]+)\" ]]; then
        export TICKS_SESSION="${TICKS_SESSION:-${BASH_REMATCH[1]}}"
        [ -z "${hook_tmp:-}" ] || export TICKS_WARNED="$hook_tmp/claude-rule-gate/${BASH_REMATCH[1]}-ticks-warned"
      fi
      [[ ! $payload =~ \"stop_hook_active\"[[:space:]]*:[[:space:]]*true ]] || export TICKS_STOP_ACTIVE=true
    fi
    ticks_guard ;;
  count|pending)
    if [ ${#args[@]} -ne 0 ] || ! [[ $session =~ ^[A-Za-z0-9_.-]+$ ]] || ! [[ $offset =~ ^[0-9]+$ ]] \
      || ! [[ $limit =~ ^[0-9]*$ ]]; then usage >&2; exit 2; fi
    if [ "$cmd" = pending ]; then ticks_pending "$session" "$own" "$limit" "$offset"; exit; fi
    n="$(ticks_count "$session" "$own")"; [[ $n =~ ^[0-9]+$ ]] || exit 2; echo "$n" ;;
  sample)
    # sample --expired [<n>]: the only source so far is expired.md.
    if [ "${args[0]:-}" != --expired ] || [ ${#args[@]} -gt 2 ] || ! [[ ${args[1]:-20} =~ ^[1-9][0-9]*$ ]] \
      || ! [[ $session =~ ^[A-Za-z0-9_.-]+$ ]]; then usage >&2; exit 2; fi
    ticks_sample_expired "$session" "${args[1]:-20}" ;;
  legacy-check)
    if [ ${#args[@]} -ne 1 ] || [ ! -r "${args[0]}" ]; then usage >&2; exit 2; fi
    ticks_legacy_check "${args[0]}" ${at[@]+"${at[@]}"} ;;
  -h|--help) usage ;;
  *) usage >&2; exit 2 ;;
esac
