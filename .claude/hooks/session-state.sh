#!/usr/bin/env bash
#
# SICHERN before a compaction or a switch (ww3d/playbook#487): what the session was told, asked, decided and
# promised since its cursor, held against the texts of its carriers. Generic, byte-identical across consumers;
# a command the session runs, no hook. Core: lib/state.sh; the report after each cut: lib/cut.sh.
#
# Usage:  bash session-state.sh save [--carrier <owner/repo#N>]... [--transcript <path>] [--session <id>]
#         bash session-state.sh report [--undone] [--transcript <path>] [--session <id>]
#         bash session-state.sh report --replay <transcript>...
#         bash session-state.sh restore --from <owner/repo#N | its issue URL> [--predecessor <name>]
#              [--carrier <owner/repo#N>]... [--session <id>]
#         bash session-state.sh restore --none "<reason>" [--session <id>]
#         bash session-state.sh restore --succession <.agent/succession.json> [--carrier <owner/repo#N>]...
#              [--session <id>] [--minimum "<why the full restore did not end>"]
#   --carrier     a carrier of the session (tracking issue, PR); repeatable. Its body, the bodies it links
#                 (one level) and the text of PLAYBOOK_CARRIER_TEXT_CMD form the haystack.
#   --transcript  default: the marker's transcript, else <CLAUDE_CODE_SESSION_ID>.jsonl under ~/.claude/projects/*/
#   --session     default: CLAUDE_CODE_SESSION_ID
#   --undone      report the standing marker as a line with done false (restore-compact-state.sh: at once after a
#                 compaction, and a marker left over before a new one)
#   --replay      one line per main-thread compaction of each transcript on stdout, from the transcript alone;
#                 writes nothing (what needs the restore file stands in notChecked)
#   --from        restore: the carrier whose "## Hand-back" (else body) holds the predecessor's check line
#   --predecessor restore: the predecessor's name for PLAYBOOK_CARRIER_TEXT_CMD posts
#                 (default: the id of its transcript)
#   --none        restore: no predecessor (a first start) and why; lifts the lock of /controller-mode like --from
#                 and the lock of a switch
#   --succession  restore: the file the starting tool left (restore-compact-state.sh at the start runs it)
#
# Files, under <project>/.agent/state/ (git-ignored):
#   hooks.log          one line per process a run over its time left behind: ended by force or not (state_force_left)
#   <session>-save.md  the work list, a list of ticks.sh with its side list <session>-save.json: "- [ ] K<n> L<line>
#                      <UTC> <art>: <text>" per candidate no carrier holds and per own report of an action (pushed,
#                      sent, commented) without its tool call in its turn (claim); the session carries each and runs
#                      save again, or closes it with ticks.sh close (a reference that holds the box's core)
#   <session>-pairs.md "L<line> <art>: <candidate> => <owner/repo#N> (id|exact): <carrier line>" per candidate a
#                      carrier holds by its delivery id or its whole text in one line, rebuilt each run; a helper
#                      checks them where the kind compacts (pair-check.md)
#   <session>.json     cursor (transcript, line, uuid), checked (UTC), checkedAt, checkLine and the carriers,
#                      written on exit 0 of save; lastCutUuid and lastCutLine, the newest boundary report has seen;
#                      revivedFrom, the id a revived session took its state from
#   ticks/<session>/unexamined.json  transcript and line, the end of the reading whose unexamined sentences a
#                      report counted; written by every save, also one that breaks its self-check
#   ticks/<session>/restored.json    the same for the predecessor's transcript, written by a successor's restore
#   cuts.jsonl         one JSON line per cut (v 1), sent true once PLAYBOOK_CARRIER_TEXT_CMD report --file <path> (the
#                      line in a temp file) took it; a line with sent false (sendError, sendTries) goes again at the
#                      next report
#
# report: the marker <gate>/<session>-cut-pending of restore-compact-state.sh as a line (done true, freeAt now),
# then each main-thread boundary since the last reported one without a line (hook none), then the channel. save
# does the same as its first step, a standing marker as done false. Nothing of it ever blocks.
#   ticks/<session>/carriers.txt.gz  the carrier text this save read, a stamp and the carrier list in its head; the
#                      restore matches against it alone, without the forge (ww3d/playbook#750, decision 3)
#   The channel is asked "text --since <UTC>" from the second save on. Only a save packs cold lists
#   (ticks/<session>/archive-<from>-<to>.tar.xz) and sweeps temp leftovers (ww3d/playbook#767).
# Exit: save - 0 coverage and balance hold, open entries or not (cursor and check line written, the check line
# printed; ww3d/playbook#750, decision 9), 4 the self-check broke ("self-check: <what>", no cursor), 2 a read
# error (transcript, carrier, jq or gh missing) or a usage error; the output names what was missing.
# report - 0 done (a missing transcript is a line with transcript-unreadable, a missing jq a bare line with notChecked
# jq), 2 a failed read or a usage error;
# with --replay the lines on stdout, 2 where no transcript was readable.
# restore --from (lib/successor.sh): the successor's <session>-restore.md from the predecessor's transcript after the
# cursor of its check line, the carriers changed since that line and the predecessor's open posts, then the lock and a
# marker cut=switch as after a compaction. Exit 0 written (an unreadable transcript is named in the file), 2 a read
# error (the carrier, jq or gh missing) or a usage error.
# Every call but report --replay ends after PLAYBOOK_STATE_LIMIT_SEC (300) seconds at the latest: exit 124, 137
# where only KILL ended it, or 143 after a caller's TERM; a save ended so has written no cursor.
# save and restore check the state of every reference in the pairs and open boxes (lib/stale.sh): a contradiction is
# a box "stale: ...", an unresolved reference the note "stale check: <n> not checked (<why>)".
# A start of /controller-mode leaves <gate>/<session>-restore-owed (require-rule-read.sh): every call but reading and
# this restore is refused until restore --from has written the restore file or restore --none named its reason.
# restore --none: removes that marker and appends a line cut "no-predecessor" with the reason to cuts.jsonl, sent with
# the next report; while the lock of a switch stands (cut=switch), it lifts that lock instead and reports the switch
# with the reason. Exit 0 done, 1 an empty reason, 2 a usage error.
# restore --succession: as --from, the carrier being the file's task where it is owner/repo#N, else none; the read
# starts at the predecessor's bookmark, the newest cursor in <workDir>/.agent/state/<id>.json, else at the check line
# where it names one of the file's transcripts, else at line 1. On exit 0 it leaves
# <state>/<session>-succession.done, and a later start of the session does not read the file again.
# restore --succession --minimum "<why>": what the start writes when the full restore did not end in its time: the
# restore file from the predecessor's newest list (the order, the maintainer's sentences and the open boxes it holds)
# with a line on what is missing, the lock and the marker; .done notes minimum=yes. Exit 0 written, 2 not.
set -uo pipefail

# Every run but report --replay ends inside its limit, with all it started (ww3d/playbook#750): a TERM that meets bash
# while it builds a pipe leaves the writer blocked for good, so the run has a process group of its own, ended with KILL
# once it went over its time or took a TERM - also where the shell died at the TERM and a child did not. A `timeout`
# inside the run has a group of its own and an orphan no parent to find it by: what is left of a run is found by the
# run's mark in its environment, in this session only - what left the session is meant to stay. A search can miss a
# marked process: one in an exec can show no environment (Git Bash: of 373 searches, 7 did not find a process that did
# nothing but exec), and a sleeping one was missed too (ww3d/playbook#632). So one search that finds nothing does not
# end the sweep: three in a row do.
state_sweep() { # mark -> ends every process of this session that carries it, but this shell
  local me="$BASHPID" sid s f p st found quiet=0
  { read -r s < "/proc/$me/stat"; } 2>/dev/null || return 0
  read -r _ _ _ sid _ <<< "${s##*) }"
  for _ in 1 2 3 4 5 6 7 8; do
    found=''
    while IFS= read -r f; do
      p="${f#/proc/}"; p="${p%/environ}"
      { read -r s < "/proc/$p/stat"; } 2>/dev/null || continue
      read -r st _ _ s _ <<< "${s##*) }"
      if [ "$s" = "$sid" ] && [ "$p" != "$me" ] && [ "$st" != Z ] && kill -KILL "$p" 2>/dev/null; then found=1; fi
    done <<< "$(grep -lzxF "PLAYBOOK_STATE_RUN=$1" /proc/[0-9]*/environ 2>/dev/null)"
    if [ -n "$found" ]; then quiet=0; elif ((++quiet >= 3)); then break; fi
  done
}
# Git Bash: a bash stuck in its own start outlives the group's KILL, burns a core and holds the caller's pipe open
# (ww3d/playbook#827). What of the run's own group still stands a second later is ended as a Windows process, and each
# such end is one line in .agent/state/hooks.log. Only members of that group, never a process by name or number.
state_force_left() { # group [proc-folder end-program]
  local proc="${2:-/proc}" end="${3:-taskkill}" log="${CLAUDE_PROJECT_DIR:-$PWD}/.agent/state"
  local look d s st g sid own cmd win run rc how
  local -a left=()
  case "${OSTYPE:-}" in msys*|cygwin*) ;; *) return 0 ;; esac
  # A member keeps this shell's session; a process that got the group's number anew has one of its own.
  { read -r s < "$proc/$$/stat"; } 2>/dev/null || return 0
  read -r _ _ _ own _ <<< "${s##*) }"
  for look in 1 2; do
    left=()
    for d in "$proc"/[0-9]*; do
      { read -r s < "$d/stat"; } 2>/dev/null || continue
      read -r st _ g sid _ <<< "${s##*) }"
      if [ "$g" = "$1" ] && [ "$sid" = "$own" ] && [ "$st" != Z ]; then left+=("${d##*/}"); fi
    done
    [ ${#left[@]} -gt 0 ] || return 0
    [ "$look" = 2 ] || sleep 1
  done
  mkdir -p "$log" 2>/dev/null
  run="${state_run:-unknown}"
  for d in "${left[@]}"; do
    cmd="$({ tr '\0\n' '  ' < "$proc/$d/cmdline"; } 2>/dev/null)"; cmd="${cmd% }"
    # Its Windows number and, in the same step, once more whether it is still a member: only that one process ends.
    win='' s=''
    { read -r win < "$proc/$d/winpid"; read -r s < "$proc/$d/stat"; } 2>/dev/null
    read -r st _ g sid _ <<< "${s##*) }"
    [ -n "$win" ] && [ "$g" = "$1" ] && [ "$sid" = "$own" ] && [ "$st" != Z ] || continue
    # No /T and not `kill -f`: that ends descendants found by a Windows parent number, which may be anyone's by now.
    rc=0
    MSYS_NO_PATHCONV=1 MSYS2_ARG_CONV_EXCL='*' "$end" /F /PID "$win" > /dev/null 2>&1 || rc=$?
    how='ended by force'; [ "$rc" = 0 ] || how="not ended (exit $rc of the end by force)"
    printf '%s stuck process %s: pid %s, winpid %s, group %s, run time %ss, command %s, call %s\n' \
      "$(date -u +%Y-%m-%dT%H%M%SZ)" "$how" "$d" "$win" "$1" "$SECONDS" "${cmd:-unknown}" "${run//[$'\r\n']/ }" \
      2>/dev/null >> "$log/hooks.log"
  done
}
state_alive() { # pid -> runs, a zombie not counted
  local s
  { read -r s < "/proc/$1/stat"; } 2>/dev/null || return 1
  s="${s##*) }"; [ "${s:0:1}" != Z ]
}
if [ -z "${PLAYBOOK_STATE_BOUND:-}" ] && [ "${2:-}" != --replay ] && command -v timeout >/dev/null 2>&1; then
  mark="$$.$RANDOM$RANDOM"
  PLAYBOOK_STATE_RUN="$mark" PLAYBOOK_STATE_BOUND=$$ timeout -v -k 3 "${PLAYBOOK_STATE_LIMIT_SEC:-300}" "$BASH" "$0" "$@" <&0 &
  bound=$!
  trap 'kill -TERM "$bound" 2>/dev/null' TERM INT HUP
  rc=0
  while :; do
    wait "$bound"; rc=$?
    kill -0 "$bound" 2>/dev/null || break
  done
  state_run="$0 $*"
  case "$rc" in 124|137|143) kill -KILL -- "-$bound" 2>/dev/null; state_force_left "$bound" ;; esac
  state_sweep "$mark"
  exit "$rc"
fi
# A caller's KILL reaches its own process group only, not this one: once the shell above is gone, the run is ended.
# The watcher is no job of this shell, so a bare `wait` never waits for it; it ends with this shell.
if [ -n "${PLAYBOOK_STATE_BOUND:-}" ] && [ -r /proc/self/stat ]; then
  ( { while kill -0 "$$" 2>/dev/null && state_alive "$PLAYBOOK_STATE_BOUND"; do sleep 1; done
      state_alive "$PLAYBOOK_STATE_BOUND" || { state_sweep "${PLAYBOOK_STATE_RUN:-}"; kill -KILL -- "-$PPID"; }
    } & ) < /dev/null > /dev/null 2>&1
fi
unset PLAYBOOK_STATE_BOUND

# shellcheck source=SCRIPTDIR/lib/state.sh
. "${BASH_SOURCE[0]%/*}/lib/state.sh"
# shellcheck source=SCRIPTDIR/lib/cut.sh
. "${BASH_SOURCE[0]%/*}/lib/cut.sh"

usage() { sed -n '7,28p' "$0" | sed 's/^# \{0,1\}//'; }
cmd="${1:-}"
case "$cmd" in save|report|restore) shift ;; *) usage >&2; exit 2 ;; esac
carriers=(); transcript=""; session="${CLAUDE_CODE_SESSION_ID:-}"; undone=""; from=""; pred=""; none=""; none_set=""
succ_file=""; succ_nocarrier=""; none_switch=""; minimum=""
carrier_of() { # owner/repo#N or its issue URL -> owner/repo#N on stdout, exit 1 where it is neither
  local c="$1"
  [[ $c =~ ^https://github\.com/([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)/(issues|pull)/([0-9]+)/?$ ]] && c="${BASH_REMATCH[1]}#${BASH_REMATCH[3]}"
  [[ $c =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+$ ]] && printf '%s' "$c"
}
if [ "$cmd" = report ] && [ "${1:-}" = --replay ]; then
  shift
  [ $# -gt 0 ] || { usage >&2; exit 2; }
  command -v jq >/dev/null 2>&1 || { echo "jq missing" >&2; exit 2; }
  readable=0
  for t in "$@"; do [ ! -r "$t" ] || readable=1; done
  cut_replay "$@"
  [ "$readable" = 1 ] || exit 2
  exit 0
fi
while [ $# -gt 0 ]; do
  case "$1" in
    --carrier) [ "$cmd" != report ] || { usage >&2; exit 2; }
      [[ ${2:-} =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9]+$ ]] || { echo "--carrier takes owner/repo#N: '${2:-}'" >&2; exit 2; }
      carriers+=("$2"); shift 2 ;;
    --undone) [ "$cmd" = report ] || { usage >&2; exit 2; }
      undone=1; shift ;;
    --from) [ "$cmd" = restore ] || { usage >&2; exit 2; }
      from="$(carrier_of "${2:-}")" || { echo "--from takes owner/repo#N or its issue URL: '${2:-}'" >&2; exit 2; }
      shift 2 ;;
    --succession) if [ "$cmd" != restore ] || [ -z "${2:-}" ]; then usage >&2; exit 2; fi
      succ_file="$2"; shift 2 ;;
    --minimum) if [ "$cmd" != restore ] || [ -z "${2:-}" ]; then usage >&2; exit 2; fi
      minimum="$2"; shift 2 ;;
    --none) if [ "$cmd" != restore ] || [ $# -lt 2 ]; then usage >&2; exit 2; fi
      none="$2"; none_set=1; shift 2 ;;
    --predecessor) [ "$cmd" = restore ] || { usage >&2; exit 2; }
      [[ ${2:-} =~ ^[A-Za-z0-9_.-]+$ ]] || { echo "--predecessor takes a session name: '${2:-}'" >&2; exit 2; }
      pred="$2"; shift 2 ;;
    --transcript) transcript="${2:-}"; shift 2 || { usage >&2; exit 2; } ;;
    --session) session="${2:-}"; shift 2 || { usage >&2; exit 2; } ;;
    -h|--help) usage; exit 0 ;;
    *) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
  esac
done
[[ $session =~ ^[A-Za-z0-9_-]+$ ]] || { echo "no session id: set CLAUDE_CODE_SESSION_ID or pass --session" >&2; exit 2; }
[ ${#carriers[@]} -eq 0 ] || mapfile -t carriers <<< "$(printf '%s\n' "${carriers[@]}" | sort -u)"
if [ "$cmd" = restore ] && [ -n "$none_set" ]; then
  if [ -n "$from$pred$succ_file" ] || [ ${#carriers[@]} -gt 0 ]; then
    echo "restore --none takes no --from, --predecessor, --succession or --carrier" >&2; exit 2
  fi
  [[ $none =~ [^[:space:]] ]] || { echo "restore --none takes the reason why there is no predecessor: '$none'" >&2; exit 1; }
  # The way out of the lock of /controller-mode and of a switch: lifted first, so nothing below (jq, the cuts file)
  # can keep it.
  # The gate folder may not stand yet (a cleaned temp folder, the session's first step): -restored needs it.
  rm -f "$cut_gate/$session-restore-owed"
  { mkdir -p "$cut_gate" && : > "$cut_gate/$session-restored"; } 2>/dev/null || echo "cannot write $cut_gate/$session-restored" >&2
  if grep -qx 'cut=switch' "$cut_gate/$session-compact-lock" 2>/dev/null; then
    rm -f "$cut_gate/$session-compact-lock" "$cut_gate/$session-compact-lock-denies"; none_switch=1
  fi
fi
[ -z "$from" ] || [ -z "$succ_file" ] || { echo "restore takes --from or --succession, not both" >&2; exit 2; }
[ -z "$minimum" ] || [ -n "$succ_file" ] || { echo "restore --minimum takes --succession" >&2; exit 2; }
nojq=""; command -v jq >/dev/null 2>&1 || nojq=1
[ -z "$nojq" ] || [ "$cmd" = report ] || { echo "jq missing" >&2; exit 2; }
[ ${#carriers[@]} -eq 0 ] || command -v gh >/dev/null 2>&1 || { echo "gh missing" >&2; exit 2; }
if [ "$cmd" = restore ] && [ -z "$none_set" ] && [ -z "$succ_file" ]; then
  [ -n "$from" ] || { echo "restore takes --from <owner/repo#N>, --succession <file> or --none \"<reason>\"" >&2; usage >&2; exit 2; }
  command -v gh >/dev/null 2>&1 || { echo "gh missing" >&2; exit 2; }
fi

if [ "$cmd" = report ] || [ "$cmd" = restore ]; then
  # The marker names the transcript of its compaction; an unreadable one is a line, not an error.
  [ -n "$transcript" ] || [ ! -r "$cut_gate/$session-cut-pending" ] \
    || transcript="$(cut_marker_get "$cut_gate/$session-cut-pending" transcript)"
  state_transcript "$transcript" "$session" 2>/dev/null || state_tx=""
else
  state_transcript "$transcript" "$session" || exit 2
fi
# The project: CLAUDE_PROJECT_DIR, else the session's own cwd from its transcript, else git, else here.
root="${CLAUDE_PROJECT_DIR:-}"
[ -n "$root" ] || [ -z "$state_tx" ] || { root="$(head -n 20 "$state_tx" | jq -r 'select(.cwd? | type == "string") | .cwd' 2>/dev/null | head -n 1)"; root="${root%$'\r'}"; [ -d "$root" ] || root=""; }
[ -n "$root" ] || root="$(git rev-parse --show-toplevel 2>/dev/null)" || root="$PWD"
state_dir="${root%/}/.agent/state"
mkdir -p "$state_dir" || { echo "cannot write $state_dir" >&2; exit 2; }
state_file="$state_dir/$session.json"; list="$state_dir/$session-save.md"; pairs="$state_dir/$session-pairs.md"

if [ "$cmd" = restore ]; then
  # shellcheck source=SCRIPTDIR/lib/successor.sh
  . "${BASH_SOURCE[0]%/*}/lib/successor.sh"
  cut_facts "$root" "$session"
  if [ -n "$none_set" ]; then
    if [ -n "$none_switch" ] && [ -f "$cut_gate/$session-cut-pending" ]; then succ_none_switch "$none" "$state_dir/cuts.jsonl" || exit 2
    else succ_none "$none" "$state_dir/cuts.jsonl" || exit 2; fi
    exit 0
  fi
  if [ -n "$succ_file" ]; then
    succ_file_read "$succ_file" || { echo "succession file not readable as version 1: $succ_file" >&2; exit 2; }
    from="$(carrier_of "$succ_ftask")" || from=""
    # Without gh the carrier is not read: the restore stands without it, and its head says so.
    if [ -n "$from" ] && ! command -v gh >/dev/null 2>&1; then succ_nocarrier="gh is missing, so the carrier $from was not read"; from=""; fi
  fi
  if [ -n "$minimum" ]; then succ_minimum "$minimum" || exit 2
  else succ_restore "$from" "$pred" ${carriers[@]+"${carriers[@]}"} || exit 2; fi
  [ -z "$succ_file" ] || printf 'predecessor=%s\nat=%s\n%s' "$succ_fpred" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" \
    "${minimum:+minimum=yes$'\n'}" > "$state_dir/$session-succession.done" \
    || echo "cannot write $state_dir/$session-succession.done: the next start reads the succession again" >&2
  exit 0
fi

# The report after each cut: report itself, and the first step of save (a standing marker as done false).
if [ -n "$nojq" ]; then
  # Without jq the marker's cut still gets its line: a bare one with notChecked jq, then the marker of a done cut goes;
  # an undone one stays for its caller, as with jq. A marker that cannot be read or a line that cannot be written ends
  # with 2 and keeps it (ww3d/playbook#764).
  nm="$cut_gate/$session-cut-pending"
  if [ -e "$nm" ]; then
    { : < "$nm"; } 2>/dev/null || { echo "cannot read $nm" >&2; exit 2; }
    d=true; [ -z "$undone" ] || d=false
    cut_bare "$session" "$d" "$(cut_marker_get "$nm" cut)" >> "$state_dir/cuts.jsonl" \
      || { echo "jq missing, and cannot write $state_dir/cuts.jsonl" >&2; exit 2; }
    [ -n "$undone" ] || rm -f "$nm"
  fi
  echo "jq missing: bare line in $state_dir/cuts.jsonl" >&2
  exit 0
fi
cut_facts "$root" "$session"
if [ "$cmd" = report ]; then
  mode="done"; [ -z "$undone" ] || mode=undone
  cut_report "$mode" "$state_tx" "$session" "$state_file" "$state_dir/cuts.jsonl" || { echo "report failed" >&2; exit 2; }
  echo "report: $state_dir/cuts.jsonl"
  exit 0
fi
# After rc revive: the old id's cursor, check line, carriers, last list and last reported boundary come along
# (lib/state.sh, state_revive) - before the report, which would count the copied boundary as new.
CLAUDE_PROJECT_DIR="$root" state_revive "$state_dir" "$session" "$state_tx" || { echo "cannot take over the state of the revived session" >&2; exit 2; }
[ -z "$state_revived" ] || echo "revived from $state_revived: its cursor, check line, carriers and last list taken over"
# A restore that did not run to its end: read from the cursor, not from behind its boundary.
hold=""; ! cut_pending "$cut_gate/$session-cut-pending" || hold=1
state_old_unfinished "$state_dir" "$state_file" "$cut_gate" || hold=1; [ -z "$state_unfinished" ] || hold=1
# The old id's standing marker gives its cut the line restore-incomplete, before the report of this id reads the
# copied boundary. Marked reported=1 it stays until the work list holds the old lines.
old_marker="$cut_gate/${state_unfinished:--}-cut-pending"
if [ -n "$state_unfinished" ] && cut_pending "$old_marker" && ! grep -q '^reported=1' "$old_marker"; then
  old_tx="$(state_old_transcript "$state_dir" "$state_unfinished" "$state_tx")" || old_tx=""
  # A report that fails keeps the marker for the next save and says so (ww3d/playbook#764).
  if cut_report undone "$old_tx" "$state_unfinished" "$state_dir/$state_unfinished.json" "$state_dir/cuts.jsonl"; then
    printf 'reported=1\n' >> "$old_marker" || echo "cannot write $old_marker" >&2
  else echo "report of $state_unfinished's cut: not written, its marker stays for the next save" >&2; fi
fi
if cut_report undone "$state_tx" "$session" "$state_file" "$state_dir/cuts.jsonl"; then rm -f "$cut_gate/$session-cut-pending"
else echo "report of the last cut: not written, its marker stays for the next save" >&2; fi
state_cursor "$state_file" "$state_tx" "$hold"
echo "$state_start_note${state_unfinished:+, the restore of $state_unfinished did not finish}"

work="$(hook_mktemp -d session-state)" || { echo "no temp folder" >&2; exit 2; }
trap 'rm -rf "$work"' EXIT
unexamined_mark="$(state_unexamined_mark "$state_dir" "$session")"
state_extract "$state_tx" "$state_start" "$(state_unexamined_from "$unexamined_mark" "$state_tx")" > "$work/cand.jsonl" || { echo "transcript not parsed: $state_tx" >&2; exit 2; }
STATE_SINCE="$(CLAUDE_PROJECT_DIR="$root" state_since "$session" "$state_file")" state_haystack "$work" "${carriers[@]}" || exit 2
# The text this save read, for the restore without the forge (ww3d/playbook#750, decision 3).
state_carriers_save "$work" "$state_dir/ticks/$session/carriers.txt" ${carriers[@]+"${carriers[@]}"} || echo "carriers.txt not written"
[ ${#carriers[@]} -gt 0 ] || echo "no --carrier: only the further channel is the haystack"
printf '%s' "$state_hay_note"
[ ${#state_bodies[@]} -eq 0 ] || state_open_point_warnings "${state_bodies[@]}"
state_match "$work" "$work/cand.jsonl" > "$work/open.jsonl" || { echo "match failed" >&2; exit 2; }
# A reported action without its tool call in the turn is a box too, carried or not (ww3d/playbook#621).
if state_claims "$state_tx" "$work/cand.jsonl" "$work" > "$work/claims-open.jsonl"; then
  cat "$work/claims-open.jsonl" >> "$work/open.jsonl" || { echo "cannot write $work/open.jsonl" >&2; exit 2; }
else
  echo "claims: not checked (the tool calls were not read)"
fi
# The state of every reference in the pairs and the open boxes of the carriers, checked here (ww3d/playbook#672).
# A line that was not read is said; a box that cannot reach the work list fails the save (ww3d/playbook#764).
state_stale_lines "$work" "$work/pairs.txt" ${carriers[@]+"${carriers[@]}"} > "$work/stale-lines.jsonl" \
  || echo "stale check: not every carrier body or pair was read"
{ state_stale "$work/stale-lines.jsonl" "$work" && state_fork_tail "$state_dir" "$state_file" "$state_tx" "$work" \
  && { [ -z "$state_unfinished" ] || state_fork_gap "$state_dir" "$state_unfinished" "$state_tx"; }; } >> "$work/open.jsonl" \
  || { echo "stale or fork check failed, or $work/open.jsonl not written" >&2; exit 2; }
stale_note="$(head -n 1 "$work/stale.note" 2>/dev/null | tr -d '\r')"
[ -z "$stale_note" ] || echo "$stale_note"
# The pairs, rebuilt each run: what a carrier holds, with the carrier line that holds it; only those no pattern
# judges, filled up to 8 from before the cursor.
if ! { cp "$work/pairs.txt" "$work/pairs.run" && state_pairs_plain < "$work/pairs.run" > "$work/pairs.plain" \
  && state_pairs_fill "$work" "$state_tx" "$state_start" "$work/pairs.plain" > "$pairs"; }; then
  echo "cannot write $pairs" >&2; exit 2
fi
cs_json="$(printf '%s\n' ${carriers[@]+"${carriers[@]}"} | jq -R 'select(length > 0)' | jq -sc .)" || cs_json='[]'
unexamined="$(state_unexamined_new "$work/cand.jsonl" "$unexamined_mark" "$state_tx")"
# Stage b of the old inputs (ww3d/playbook#750, decision 9): the own rc calls of the whole transcript; unread, none
# settles.
state_settle_calls "$state_tx" "$work" > "$work/settle.json" || { echo "settle: the own rc calls were not read, no message settles"; rm -f "$work/settle.json"; }
CLAUDE_PROJECT_DIR="$root" cutlist_settle="$work/settle.json" state_worklist "$work/open.jsonl" "$list" "$session" "${unexamined:-0}" "$work" "$cs_json" \
  || { echo "cannot write $list" >&2; exit 2; }
[ -z "$state_unfinished" ] || ! grep -q '^reported=1' "$old_marker" 2>/dev/null || rm -f "$old_marker"
# The self-check (ww3d/playbook#750, decision 5): coverage and balance; a break leaves the cursor where it was.
CLAUDE_PROJECT_DIR="$root" state_self_check "$session" "$session" "$work/cand.jsonl" "$work/open.jsonl" "$work" > "$work/check.json" \
  || echo '{"check": ["not run (read error)"]}' > "$work/check.json"
# Only a save packs cold lists and sweeps leftovers (ww3d/playbook#767), before the report counts the bytes.
CLAUDE_PROJECT_DIR="$root" cutpack_save "$session" > "$work/swept.json" \
  && jq -c --slurpfile sw "$work/swept.json" '. + $sw[0]' "$work/check.json" > "$work/check.swept" \
  && mv -f "$work/check.swept" "$work/check.json" || echo "packing of the save: not counted"
# The save is a cut too (question 1916 a): its report carries the balance of its list and the self-check.
CLAUDE_PROJECT_DIR="$root" cut_save "$session" "$state_cut" "$state_dir/cuts.jsonl" "$root" "$work/check.json" || echo "report of the save: not written"
# A check that cannot be read is a break: the cursor stays (ww3d/playbook#764).
breaks="$(jq -r '.check | if type == "array" then .[] else empty end' "$work/check.json" | tr -d '\r')" || breaks="check.json not read"
[ -z "$breaks" ] || { printf 'self-check: %s\n' "$breaks"; exit 4; }
own_open="$(jq -r '.ownOpen // 0' "$work/check.json" | tr -d '\r')"
[ "$state_open" -eq 0 ] || echo "$state_open open in $state_cut (bash .claude/hooks/ticks.sh pending): carry each to a carrier, or close it with bash .claude/hooks/ticks.sh close <id> erledigt <reference> | ungeprueft <reason> | abgelegt <reason> --list $state_cut"
[ "${own_open:-0}" -eq 0 ] || echo "$own_open own sentences open, without a duty: bash .claude/hooks/ticks.sh pending --own"
{ IFS= read -r old_open; IFS= read -r old_at; } \
  <<< "$(jq -r '(.openOld // 0 | tostring), (.oldestOldAt // "-")' "$work/check.json" | tr -d '\r')"
if ! [[ $old_open =~ ^[0-9]+$ ]]; then echo "old open: not counted, $work/check.json not readable"
elif [ "$old_open" -gt 0 ]; then echo "$old_open old open, oldest since $old_at: bash .claude/hooks/ticks.sh pending --old"; fi

end_line=""; end_uuid=""
{ IFS= read -r end_line; IFS= read -r end_uuid; } <<< "$(jq -r 'select(has("end")) | .end // {} | (.line // "" | tostring), (.uuid // "")' < "$work/cand.jsonl")" || true
# A jq for Windows ends its lines with CR LF.
end_line="${end_line%$'\r'}"; end_uuid="${end_uuid%$'\r'}"
if ! [[ $end_line =~ ^[0-9]+$ ]]; then
  end_line=$((state_start - 1))
  # Nothing new since the cursor: it stays where it was, its uuid with it (decision 1: the uuid of the last entry read).
  end_uuid="$(jq -r --arg t "$state_tx" --argjson l "$end_line" \
    'select(.cursor.transcript == $t and (.cursor.line | tostring) == ($l | tostring)) | .cursor.uuid // empty' \
    "$state_file" 2>/dev/null | tr -d '\r')" || end_uuid=""
fi
checked_at="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
checked="${checked_at:0:13}${checked_at:14:2}Z"
unchecked_note=""; [ "${state_unchecked:-0}" -eq 0 ] || unchecked_note="unchecked: $state_unchecked"
check_line="checked: $checked · cursor: $state_tx L$end_line $end_uuid${unchecked_note:+ · $unchecked_note}${stale_note:+ · $stale_note}"
# The restore after the next compaction starts behind this cursor and asks the forge for what changed since
# checkedAt at these carriers (restore-compact-state.sh). The report's lastCut fields stay.
last_cut="$(jq -c '{lastCutUuid, lastCutLine} | with_entries(select(.value != null))' 2>/dev/null < "$state_file" | tr -d '\r')" || last_cut=""
[ -n "$last_cut" ] || last_cut='{}'
# The size the save saw: remind-before-compact.sh asks for the next save only where the transcript grew past it.
tx_bytes="$(($(wc -c < "$state_tx" 2>/dev/null || echo 0)))"
jq -n --argjson lc "$last_cut" --arg t "$state_tx" --argjson l "$end_line" --arg u "$end_uuid" --arg c "$checked" --arg a "$checked_at" \
  --argjson b "$tx_bytes" --arg k "$check_line" --args '{cursor: {transcript: $t, line: $l, uuid: $u, bytes: $b}, checked: $c, checkedAt: $a,
  checkLine: $k, carriers: $ARGS.positional} + $lc' ${carriers[@]+"${carriers[@]}"} > "$state_file.tmp" \
  || { echo "cannot write $state_file" >&2; exit 2; }
mv -f "$state_file.tmp" "$state_file" || { echo "cannot write $state_file" >&2; exit 2; }
echo "$check_line"
exit 0
