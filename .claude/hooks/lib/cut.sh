# shellcheck shell=bash
# shellcheck disable=SC2034 # cut_* globals are read by session-state.sh
# Sourced by session-state.sh, never run: the report after each cut (ww3d/playbook#487, decision log
# docs/decisions/2026-11-12T2316Z-playbook-487-meldung-decisions.md, decisions 24-30). One JSON line per compaction
# of the main thread with what only the session's hooks know - saved before, boxes at the restore, lock denials,
# seconds and tokens until free - to <project>/.agent/state/cuts.jsonl and to PLAYBOOK_CARRIER_TEXT_CMD report --file.
# It never blocks: `alarm` is a field and nothing else.
#
# The marker <gate>/<session>-cut-pending (restore-compact-state.sh) holds "key=value" lines: cut, at, from (the
# transcript's line count at the hook - the main thread's boundary is written only after it), transcript, restore,
# need=<name> per need of the lock, stopHolds (pb-hook stop counts the turn ends that warn after the cut;
# it holds none). A switch's marker (session-state.sh restore --from) has cut=switch and adds predecessor,
# saved (true where the predecessor's check line named a cursor) and history (unreadable where its transcript was
# not read); restore --none adds none=<reason>. The marker after /clear (restore-compact-state.sh) has cut=clear and
# the same keys, the session before /clear as predecessor.
# After a compaction restore-compact-state.sh also writes the cut's line at once (question 2066): cutId and cutAt in
# the marker give the line the fields cutId, cutAt and transcript, which stand in it before the boundary does; the
# report that completes the cut takes that line's place.
# restore-compact-state.sh writes the marker with restore=pending before it reads; where the hook did not run to its
# end, that stays. A restore that ran out of its budget adds incomplete=<seconds>. Both give the cut the alarm
# restore-incomplete (ww3d/playbook#750); a pending marker's cut is never done.

# shellcheck source=SCRIPTDIR/tempdir.sh
. "${BASH_SOURCE[0]%/*}/tempdir.sh"
hook_tmpdir || true # no temp folder: no marker can be made or read below /dev/null
# The lists of the cuts (lib/cutlist.sh, through lib/ticks.sh) give the balance of a report.
# shellcheck source=SCRIPTDIR/ticks.sh
declare -F cutlist_balance >/dev/null || . "${BASH_SOURCE[0]%/*}/ticks.sh"
cut_gate="${hook_tmp:-/dev/null}/claude-rule-gate"
cut_now() { TZ=UTC0 printf -v cut_ts '%(%Y-%m-%dT%H:%M:%SZ)T' -1; } # the time now in cut_ts, no process
cut_epoch() { date -u -d "$1" +%s 2>/dev/null; } # ISO time -> seconds, empty where unreadable

# The main thread's boundaries, from one grep over the transcript: arrays cut_bl (line), cut_bb (byte offset of the
# line), cut_bu (uuid), cut_bt (timestamp). Reads start at a byte offset, so a long transcript costs no extra pass.
cut_index() { # transcript
  cut_bl=(); cut_bb=(); cut_bu=(); cut_bt=()
  local l b u t
  while read -r l b u t; do
    [[ $l =~ ^[0-9]+$ ]] || continue
    cut_bl+=("$l"); cut_bb+=("$b"); cut_bu+=("$u"); cut_bt+=("$t")
  done <<< "$(grep -n -b -F '"subtype":"compact_boundary"' "$1" 2>/dev/null | grep -v -F '"isSidechain":true' \
    | awk -F: '{ u = "-"; t = "-"
        if (match($0, /"uuid":"[^"]*"/)) u = substr($0, RSTART + 8, RLENGTH - 9)
        if (match($0, /"timestamp":"[^"]*"/)) t = substr($0, RSTART + 13, RLENGTH - 14)
        print $1, $2, u, t }')"
}

# One pass from a boundary to the end of the transcript, one line per main boundary in it. Per window (boundary to
# the next): tokens once per message.id up to $cutoff (the last entry of an id carries the full output), lock
# denials, whether a turn saw the third, the restore hook's trace; in replay also the save before the boundary (a
# `session-state.sh save` call whose result printed its check line) and the version of the newest read receipt up
# to 40 lines after it. live: the boundary $muuid is the marker's (extras in $mk), the others from line $minLine on
# are silent cuts unless the restore hook's trace follows them; saved means checkedAt between the boundary before and
# this one.
# A line of a cut with a list (ww3d/playbook#727): v 2 and the list's balance, `done` its count and `freed` the turn
# end free; a box the tool passed on makes it red.
# shellcheck disable=SC2016 # jq text, not shell
cut_v2_jq='def cut_v2($b): (.done) as $f | del(.done) + {v: 2, freed: $f} + $b | if $b.byTool > 0 then .alarm = ((.alarm // []) + ["passed-on"]) else . end;
'
# shellcheck disable=SC2016 # jq text, not shell
cut_scan_jq="$cut_v2_jq"'def flat: if type == "string" then . elif type == "array" then [.[] | objects | (.text? // (.content? | flat)) // ""] | join("\n") else "" end;
def flat1: if type == "string" then . elif type == "array" then [.[] | objects | .text? // ""] | join("\n") else "" end;
def t19: (. // "")[0:19];
def tokens: [.[]] | {input: (map(.input_tokens // 0) | add // 0), cacheWrite: (map(.cache_creation_input_tokens // 0) | add // 0),
  cacheRead: (map(.cache_read_input_tokens // 0) | add // 0), output: (map(.output_tokens // 0) | add // 0)};
def line($s; $prevAt):
  ($mode == "live" and $muuid != "" and $s.uuid == $muuid) as $m
  | if $mode == "live" and ($m | not) and $s.line < $minLine then empty else
    (if $mode == "replay" then $s.saved != null
     else $checked != "" and $s.at != null and ($checked | t19) < ($s.at | t19) and ($prevAt == "" or ($checked | t19) > ($prevAt | t19)) end) as $saved
    | (if $mode == "replay" then (if $saved then $s.line - $s.saved else null end)
       elif $saved and $cursor != null then $s.line - $cursor else null end) as $gap
    | (if $m or $s.restore then "ran" else "none" end) as $hook
    | (if $m then $mk.free else "" end) as $free
    | ($free != "" and $s.at != null) as $timed
    | {v: 1, at: $now, playbookVersion: (if $mode == "replay" then $s.ver else $ver end | if . == "" then null else . end),
       repo: (if $mode == "replay" or $repo == "" then null else $repo end), session: $session, kind: $kind, place: $place,
       cut: "compact", boundaryUuid: $s.uuid, boundaryAt: $s.at, freeAt: (if $free == "" then null else $free end),
       trigger: $s.trigger, preTokens: $s.preTokens, postTokens: $s.postTokens, saved: $saved, cursorGap: $gap,
       boxes: (if $m then $mk.boxes else null end),
       lock: {denials: $s.denials, valve: $s.valve, stopHolds: (if $m then $mk.holds else 0 end), needs: (if $m then $mk.needs else {} end)},
       secondsToFree: (if $timed then ($free | t19 + "Z" | fromdate) - ($s.at | t19 + "Z" | fromdate) else null end),
       tokens: (if $timed then ($s.ids | tokens) else null end), hook: $hook, done: (if $m then $mk.done else false end),
       alarm: ((if $saved then [] else ["not-saved"] end) + (if $hook == "none" then ["silent-cut"] else [] end)
         + (if $s.valve then ["valve"] else [] end) + (if $m and ($mk.incomplete // false) then ["restore-incomplete"] else [] end)),
       notChecked: (if $m then $mk.nc else ["restore"] end)}
    | if $m then . + ($mk.ids // {}) else . end
    | if $m and ($mk.bal // null) != null then cut_v2($mk.bal) else . end
    | if $mode == "replay" then . + {cwd: $s.cwd} else . end
  end;
reduce inputs as $raw ({n: ($start - 1), cur: null, prevAt: $prevAt, out: [], tool: {}, saved: null, ver: ""};
  .n += 1
  | (if $mode == "replay" and .cur and .cur.since <= 40 then .cur.since += 1 else . end)
  | (if $mode == "replay" and ($raw | contains("| Core")) then
       ([$raw | match("Playbook ([0-9][0-9A-Za-z.+-]*) \\| Core"; "g") | .captures[0].string] | last) as $v
       | if $v then .ver = $v | (if .cur and .cur.since <= 40 then .cur.ver = $v else . end) else . end
     else . end)
  # Only the lines that can count are parsed: boundaries, denials, the restore trace, usage in the timed window,
  # and in replay the save calls and their results.
  | (.cur.timed // false) as $timed
  | if ($raw | contains("compact_boundary") or contains("After the compaction this session is locked") or contains("Restore written")
         or contains("Compact state restored") or ($timed and contains("\"usage\"")) or ($mode == "replay" and (contains("session-state.sh") or contains("cursor:")))) | not
    then . else
    ($raw | fromjson? // null) as $e
    | if ($e | type) != "object" or $e.isSidechain == true then .
      elif $e.type == "system" and $e.subtype == "compact_boundary" then
        (if .cur then .out += [line(.cur; .prevAt)] | .prevAt = (.cur.at // "") else . end)
        | .cur = {line: .n, uuid: ($e.uuid // null), at: ($e.timestamp // null), trigger: ($e.compactMetadata.trigger // null),
            preTokens: ($e.compactMetadata.preTokens // null), postTokens: ($e.compactMetadata.postTokens // null),
            cwd: ($e.cwd // null), ids: {}, denials: 0, valve: false, restore: false, saved: .saved, ver: .ver, since: 0,
            timed: ($mode == "live" and $muuid != "" and ($e.uuid // "") == $muuid)}
        | .saved = null | .ver = ""
      else
        (if .cur and ($cutoff == "" or ($e.timestamp | t19) <= ($cutoff | t19)) then
           (if $timed and $e.type == "assistant" and ($e.message.id | type) == "string" and ($e.message.usage | type) == "object"
              then .cur.ids[$e.message.id] = $e.message.usage else . end)
           | (if $raw | contains("After the compaction this session is locked") then
                # A denial is an error result that starts with the lock text; a quote of it (a grep) is none.
                ([$e.message.content? | arrays | .[] | objects | select(.type == "tool_result" and .is_error == true) | .content | flat
                  | select(test("^(PreToolUse:[A-Za-z_]+ hook error: )?After the compaction this session is locked"))]) as $d
                | .cur.denials += ($d | length) | .cur.valve = (.cur.valve or ($d | any(test("denial 3 of 3"))))
              else . end)
           # The restore hook line: "Restore written" since ww3d/playbook#620, "Compact state restored" before it.
           | (if $e.type == "attachment" and (($e.attachment.hookName? // "") | startswith("SessionStart"))
                and ($raw | contains("Restore written") or contains("Compact state restored")) then .cur.restore = true else . end)
         else . end)
        | if $mode != "replay" then .
          elif $e.type == "assistant" and ($raw | contains("session-state.sh")) then
            reduce ($e.message.content? | arrays | .[] | objects | select(.type == "tool_use")
              | select((.input.command? // "" | tostring) | test("session-state\\.sh\"?\\s+save"))) as $u (.; .tool[$u.id] = true)
          elif $e.type == "user" and ($raw | contains("cursor:")) then
            . as $acc
            | reduce ($e.message.content? | arrays | .[] | objects | select(.type == "tool_result" and .is_error != true)
                | select($acc.tool[.tool_use_id // ""] == true)) as $r (.;
                ([$r.content | flat1 | match("checked: [0-9TZ-]+ · cursor: .* L([0-9]+)") | .captures[0].string] | last) as $l
                | if $l then .saved = ($l | tonumber) else . end)
          else . end
      end
    end)
| (if .cur then .out += [line(.cur; .prevAt)] else . end) | .out[]'

# Where the session runs: web in a cloud session, local otherwise.
cut_where() { cut_place=local; [ "${CLAUDE_CODE_REMOTE:-}" != true ] || cut_place=web; }

# A line without jq: what the marker's existence says, everything else not checked. The session id is checked by its
# caller ([A-Za-z0-9_-]+), so it needs no escaping.
cut_bare() { # session, done, [cut: compact (default) or switch] -> one JSON line on stdout
  local cut=compact
  [ "${3:-}" != switch ] || cut=switch
  cut_where
  printf '{"v":1,"at":"%s","session":"%s","place":"%s","cut":"%s","hook":"ran","done":%s,"alarm":[],"notChecked":["jq"],"sent":false}\n' \
    "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$1" "$cut_place" "$cut" "$2"
}

# The project's facts for every line: version, repo, kind, place.
cut_facts() { # project root, session -> globals cut_version, cut_repo, cut_kind, cut_place
  local root="$1" url m
  cut_version=""
  m="$(cat "$root/.agents/manifest.json" 2>/dev/null)" || m=""
  [[ $m =~ \"playbookVersion\"[[:space:]]*:[[:space:]]*\"([^\"]+)\" ]] && cut_version="${BASH_REMATCH[1]//[[:space:]]/}"
  if [ -z "$cut_version" ] && [ -f "$root/VERSION" ]; then
    IFS= read -r cut_version < "$root/VERSION" || true; cut_version="${cut_version//[[:space:]]/}"
  fi
  cut_repo=""
  url="$(git -C "$root" remote get-url origin 2>/dev/null)" || url=""
  url="${url%$'\r'}"
  [[ $url =~ (://[^/]+/|^[^/@:]+@[^:]+:)([A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+)$ ]] && cut_repo="${BASH_REMATCH[2]%.git}"
  cut_kind_of "$2"
  cut_where
  return 0
}

# The list of the cut a read file names, where its side list is readable; nothing otherwise.
cut_list_of() { # read file
  local l; l="$(cutlist_of "$1")"
  [ -n "$l" ] && [ -r "$(ticks_side "$l")" ] && printf '%s' "$l"
  return 0
}
# The balance of the cut's list for the report, null where the read file names none; a list that cannot be read
# fails it, never a line without its balance (ww3d/playbook#764).
cut_balance() { # read file -> JSON on stdout
  local l; l="$(cut_list_of "$1")"
  if [ -n "$l" ]; then cutlist_balance "$l" || { echo null; return 2; }; else echo null; fi
}

# The boxes of the restore file, per section: open, carried (a proof after the last "->" naming owner/repo#N, #N or a
# link), struck (any other tick). "[u]" of the tick tool counts as open: unchecked is not carried (q1892). The box
# text itself may carry "->" and links.
cut_boxes() { # restore file -> JSON on stdout
  local l; l="$(cut_list_of "$1")"
  if [ -n "$l" ]; then
    # The list of the cut (lib/cutlist.sh): carried is a box ended with evidence, struck one read or set aside.
    jq -c "$ticks_state_jq"' . as $l | with_state
      | def how($b): ([$l.journal[] | select(.box == $b.id)] | last | .how) // null;
        def sec($t): [.boxes[] | select(.section == $t)] as $bs
        | {open: ([$bs[] | select(.state != "x")] | length), carried: ([$bs[] | select(.state == "x" and how(.) == "done")] | length),
           struck: ([$bs[] | select(.state == "x" and how(.) != "done")] | length)};
      {history: sec("History without a carrier"), changed: sec("Carriers changed since checked")}' < "$(ticks_side "$l")" | tr -d '\r'
    return
  fi
  awk '{ sub(/\r$/, "") }
    /^## / { s = ($0 == "## History without a carrier") ? "history" : ($0 == "## Carriers changed since checked") ? "changed" : ""; next }
    s == "" { next }
    /^- \[[ u]\]/ { o[s]++ }
    /^- \[[xX]\]/ { p = $0; f = 0; while ((i = index(p, "->")) > 0) { p = substr(p, i + 2); f = 1 }
      if (f && p ~ /#[0-9]+|https:\/\//) c[s]++; else x[s]++ }
    END { printf "{\"history\":{\"open\":%d,\"carried\":%d,\"struck\":%d},\"changed\":{\"open\":%d,\"carried\":%d,\"struck\":%d}}\n",
      o["history"], c["history"], x["history"], o["changed"], c["changed"], x["changed"] }' "$1"
}

# The seconds from the boundary until each need of the lock was read in full (its read marker's time).
cut_needs() { # marker, boundary ISO, session -> JSON on stdout
  local k n s be m out=""
  be="$(cut_epoch "$2")"
  while IFS= read -r k || [ -n "$k" ]; do
    case "$k" in need=*) ;; *) continue ;; esac
    n="${k#need=}"; n="${n%$'\r'}"; [[ $n =~ ^[A-Za-z0-9._-]+$ ]] || continue
    s=null
    if [ -n "$be" ] && m="$(date -r "$cut_gate/$3-read-main-$n" +%s 2>/dev/null)" && [ "$m" -ge "$be" ]; then s=$((m - be)); fi
    out+="${out:+,}\"$n\":$s"
  done < "$1"
  printf '{%s}\n' "$out"
}
cut_marker_get() { # marker, key -> the value of its last "key=" line
  local l v=""
  while IFS= read -r l || [ -n "$l" ]; do [[ $l == "$2="* ]] && v="${l#*=}"; done < "$1" 2>/dev/null
  printf '%s' "${v%$'\r'}"
}

# shellcheck source=SCRIPTDIR/mask.sh
. "${BASH_SOURCE[0]%/*}/mask.sh"

# Appends lines to the local file, each with sent false, unless one with the same boundary stands there, whatever its
# session: a forked transcript carries the boundary's uuid under a new id (ww3d/playbook#750). A line with a cutId
# takes the place of the one of that id which is not free yet - the restore hook's line, completed at the turn end -
# and is dropped where the one standing is free (question 2066).
cut_append() { # cuts file, lines (one JSON object a line)
  [ -n "$2" ] || return 0
  local -A seen=() open=() free=()
  local l k u id ch=false keep="" old=() out tmp
  if [ -r "$1" ]; then
    while IFS=' ' read -r u id k; do
      [ -n "$u" ] || continue # an empty file gives one empty line, and no array takes an empty key
      if [ "$id" != - ]; then if [ "$k" = true ]; then free["$id"]=1; else open["$id"]="$u"; fi; fi
      [ "$u" = - ] || seen["$u"]=1
    done <<< "$(awk '{ u = "-"; id = "-"
        if (match($0, /"boundaryUuid":"[^"]*"/)) u = substr($0, RSTART + 16, RLENGTH - 17)
        if (match($0, /"cutId":"[^"]*"/)) id = substr($0, RSTART + 9, RLENGTH - 10)
        print u, id, ($0 ~ /"(done|freed)":true/ ? "true" : "false") }' "$1" 2>/dev/null)"
  fi
  while IFS= read -r l; do
    [ -n "$l" ] || continue
    u=""; id=""
    [[ $l =~ \"boundaryUuid\":\"([^\"]*)\" ]] && u="${BASH_REMATCH[1]}"
    [[ $l =~ \"cutId\":\"([^\"]*)\" ]] && id="${BASH_REMATCH[1]}"
    [ -z "$id" ] || [ -z "${free["$id"]:-}" ] || continue
    # The boundary of the line to be replaced does not count against its successor.
    if [ -n "$u" ] && [ -n "${seen["$u"]:-}" ] && { [ -z "$id" ] || [ "${open["$id"]:-}" != "$u" ]; }; then continue; fi
    [ -z "$u" ] || seen["$u"]=1
    [ -z "$id" ] || [ -z "${open["$id"]:-}" ] || old+=(-e "\"cutId\":\"$id\"")
    keep+="$l"$'\n'
  done <<< "$2"
  [ -n "$keep" ] || return 0
  [ -n "${PLAYBOOK_CARRIER_TEXT_CMD:-}" ] || ch=true
  out="$(printf '%s' "$keep" | jq -c --argjson ch "$ch" '. + {sent: false} | if $ch then .notChecked = ((.notChecked // []) + ["channel"] | unique) else . end' \
    | tr -d '\r' | cut_mask)"
  [ -n "$out" ] || return 1
  if [ ${#old[@]} -eq 0 ]; then printf '%s\n' "$out" >> "$1"; return; fi
  # Written beside the file and moved over it: the standing line goes only with its successor in place.
  tmp="$1.new.$$"
  if { grep -v -F "${old[@]}" "$1"; printf '%s\n' "$out"; } > "$tmp" && mv -f "$tmp" "$1"; then return 0; fi
  rm -f "$tmp"; return 1
}

# One line that must reach the file: empty is a producer that failed (a jq ended without output), never "nothing to
# write"; the report then ends with 2 and its caller keeps the marker (ww3d/playbook#764).
cut_append_one() { [ -n "$2" ] && cut_append "$1" "$2"; } # cuts file, one JSON line

# Tenths of a second since this library was loaded; PLAYBOOK_CUT_CLOCK replaces the clock (a command printing tenths).
cut_t0="${EPOCHREALTIME/[.,]/}"
cut_clock() {
  local t
  if [ -n "${PLAYBOOK_CUT_CLOCK:-}" ]; then t="$(bash -c "$PLAYBOOK_CUT_CLOCK" 2>/dev/null | tr -d '\r')"; [[ $t =~ ^[0-9]+$ ]] || t=0
  else t="${EPOCHREALTIME/[.,]/}"; t=$(( (t - cut_t0) / 100000 )); fi
  printf '%s\n' "$t"
}

# Sends every local line with sent false to the further channel, as a file (`report --file <path>`): a line of a long
# history outgrows the command line Windows takes (ww3d/playbook#750). It marks the lines the channel took, each with
# the receipt it printed; the receiver tells a repeat by session + boundaryUuid. A line it did not take stays sent
# false with sendError and sendTries, and the lines tried least go first: one it refuses holds up none. After each send
# the file is read again and only that line is changed; each send has at most 3 s, and no send starts or runs past 8 s
# after the report began, inside its 10 s.
cut_send() { # cuts file
  [ -n "${PLAYBOOK_CARRIER_TEXT_CMD:-}" ] && [ -r "$1" ] || return 0
  grep -q -F '"sent":false' "$1" 2>/dev/null || return 0
  local tmp="$1.tmp.$$" file q i left receipt rc out why lines=()
  mapfile -t lines < "$1"; lines=("${lines[@]%$'\r'}")
  file="$(hook_mktemp cut-send)" || return 0
  printf -v q '%q %q %q' "$tmp" "$file" "$file.err"
  # shellcheck disable=SC2064 # the paths expand now, quoted by %q: the locals are gone when an EXIT trap runs
  { trap "rm -f -- $q" EXIT; trap "rm -f -- $q; exit 143" TERM INT; }
  for i in $(cut_send_order "${lines[@]}"); do
    left=$(( 80 - $(cut_clock) )); [ "$left" -gt 0 ] || break; [ "$left" -le 30 ] || left=30
    out="$(jq -c 'del(.sent, .sendError, .sendTries) | .notChecked -= ["channel"]' <<< "${lines[i]}" | tr -d '\r')"
    [ -n "$out" ] || continue
    printf '%s\n' "$out" > "$file" || break
    # Taken only with a receipt (ww3d/playbook#727, question 1855): exit 0, or 12 (queued at the receiver), and
    # exactly one line that is not empty on stdout.
    # shellcheck disable=SC2016 # $@ belongs to the inner bash
    receipt="$(timeout -k 2 "$((left / 10)).$((left % 10))" bash -c "$PLAYBOOK_CARRIER_TEXT_CMD"' "$@"' _ report --file "$file" 2>"$file.err")"
    rc=$?; [ "$rc" -ne 137 ] || rc=124
    receipt="$(printf '%s\n' "$receipt" | tr -d '\r' | grep -v '^[[:space:]]*$')"
    why=""
    if [ "$rc" -ne 0 ] && [ "$rc" -ne 12 ]; then
      # A send the end of the report cut short says nothing about its line.
      [ "$rc" -ne 124 ] || [ "$left" -eq 30 ] || break
      why="exit $rc: $(grep -m 1 -v '^[[:space:]]*$' "$file.err" | tr -d '\r' | cut_mask)"
    elif [ -z "$receipt" ] || [[ $receipt == *$'\n'* ]]; then
      why="exit $rc without a receipt of exactly one line"
    fi
    if [ -z "$why" ]; then
      out="$(jq -c --arg r "$receipt" '. + {sent: true, receipt: $r}' <<< "$out" | tr -d '\r')"
    else
      out="$(jq -c --arg why "${why:0:200}" '.sendError = $why | .sendTries += 1' <<< "${lines[i]}" | tr -d '\r')"
    fi
    { [ -n "$out" ] && cut_replace_line "$1" "${lines[i]}" "$out" "$tmp"; } || break
  done
  rm -f -- "$tmp" "$file" "$file.err"
  trap - EXIT TERM INT
}
# The indexes of the unsent lines in the order of sending: by sendTries, then as they stand.
cut_send_order() { # lines...
  local l i=0 n
  for l in "$@"; do
    if [[ $l == *'"sent":false'* ]]; then
      n=0; [[ $l =~ \"sendTries\":([0-9]+) ]] && n="${BASH_REMATCH[1]}"
      printf '%s %s\n' "$n" "$i"
    fi
    i=$((i + 1))
  done | sort -n -k 1,1 -k 2,2 | cut -d ' ' -f 2
}
# The file as it stands now, with what another report appended meanwhile; only the one line changes.
cut_replace_line() { # cuts file, old line, new line, temp file beside it
  local j fresh=()
  mapfile -t fresh < "$1"; fresh=("${fresh[@]%$'\r'}")
  for j in "${!fresh[@]}"; do [ "${fresh[j]}" != "$2" ] || { fresh[j]="$3"; break; }; done
  printf '%s\n' "${fresh[@]}" > "$4" && mv -f "$4" "$1" 2>/dev/null
}

cut_pending() { [ -f "$1" ] && [ "$(cut_marker_get "$1" restore)" = pending ]; } # marker -> its restore did not finish
cut_incomplete() { # marker -> true or false on stdout: the restore did not read or reconcile everything
  if cut_pending "$1" || [ -n "$(cut_marker_get "$1" incomplete)" ]; then echo true; else echo false; fi
}

# A line without the transcript: what the marker and the project say, the rest not checked.
cut_unreadable() { # session, done [, restore incomplete: true or false]
  cut_now; jq -n -c --arg at "$cut_ts" --arg s "$1" --arg ver "${cut_version:-}" --arg repo "${cut_repo:-}" --arg kind "${cut_kind:-unknown}" \
    --arg place "${cut_place:-local}" --argjson "done" "$2" \
    --argjson incomplete "${3:-false}" '{v: 1, at: $at, playbookVersion: (if $ver == "" then null else $ver end),
    repo: (if $repo == "" then null else $repo end), session: $s, kind: $kind, place: $place, cut: "compact",
    boundaryUuid: null, boundaryAt: null, freeAt: null, hook: "ran", done: $done,
    alarm: (["transcript-unreadable"] + (if $incomplete then ["restore-incomplete"] else [] end)),
    notChecked: ["silent-cuts", "transcript"]}' | tr -d '\r'
}

# The line of a switch (session-state.sh restore --from): no boundary - the window runs from the marker's `at` (the
# restore) to freeAt, over the successor's own transcript from the marker's line count `from` on.
# shellcheck disable=SC2016 # jq text, not shell
cut_switch_jq='def flat: if type == "string" then . elif type == "array" then [.[] | objects | (.text? // (.content? | flat)) // ""] | join("\n") else "" end;
def t19: (. // "")[0:19];
reduce (inputs | select(contains("After the compaction this session is locked") or contains("\"usage\"")) | fromjson? | objects
        | select(.isSidechain != true and ((.timestamp | t19) >= ($at | t19)) and ($free == "" or (.timestamp | t19) <= ($free | t19)))) as $e
  ({ids: {}, denials: 0, valve: false};
   (if $e.type == "assistant" and ($e.message.id | type) == "string" and ($e.message.usage | type) == "object"
      then .ids[$e.message.id] = $e.message.usage else . end)
   | ([$e.message.content? | arrays | .[] | objects | select(.type == "tool_result" and .is_error == true) | .content | flat
       | select(test("^(PreToolUse:[A-Za-z_]+ hook error: )?After the compaction this session is locked"))]) as $d
   | .denials += ($d | length) | .valve = (.valve or ($d | any(test("denial 3 of 3")))))
| {denials, valve, tokens: ([.ids[]] | {input: (map(.input_tokens // 0) | add // 0),
    cacheWrite: (map(.cache_creation_input_tokens // 0) | add // 0), cacheRead: (map(.cache_read_input_tokens // 0) | add // 0),
    output: (map(.output_tokens // 0) | add // 0)})}'
cut_switch() { # marker, own transcript ('' unreadable), session, done, freeAt ('' undone) -> one JSON line on stdout
  local mk="$1" tx="$2" at from rf h boxes=null bal=null needs scan=null nc=() saved part q
  at="$(cut_marker_get "$mk" at)"; from="$(cut_marker_get "$mk" from)"; [[ $from =~ ^[0-9]+$ ]] || from=0
  rf="$(cut_marker_get "$mk" restore)"; h="$(cut_marker_get "$mk" stopHolds)"; [[ $h =~ ^[0-9]+$ ]] || h=0
  saved="$(cut_marker_get "$mk" saved)"; [ "$saved" = true ] || saved=false
  if [ -n "$rf" ] && [ -r "$rf" ]; then { boxes="$(cut_boxes "$rf")" && bal="$(cut_balance "$rf")"; } || return 2; else nc+=(restore); fi
  [ "$(cut_marker_get "$mk" history)" != unreadable ] || nc+=(predecessor-transcript)
  needs="$(cut_needs "$mk" "$at" "$3")"
  if [ -n "$tx" ] && [ -r "$tx" ]; then
    # Through a file, as in cut_report: a pipe into a native jq for Windows costs ten times the read.
    part="$(hook_mktemp cut-switch)" || part=""
    if [ -n "$part" ]; then
      printf -v q '%q' "$part"
      # shellcheck disable=SC2064 # the path expands now, quoted by %q: the local is gone when an EXIT trap runs
      { trap "rm -f -- $q" EXIT; trap "rm -f -- $q; exit 143" TERM INT; }
      tail -n "+$((from > 20 ? from - 19 : 1))" "$tx" > "$part" 2>/dev/null \
        && scan="$(jq -R -n -c --arg at "$at" --arg free "$5" "$cut_switch_jq" "$part" 2>/dev/null | tr -d '\r')"
      rm -f "$part"; trap - EXIT TERM INT
    fi
  fi
  if [ -z "$scan" ] || [ "$scan" = null ]; then scan=null; nc+=(transcript); fi
  cut_now
  local bf rc; bf="$(cut_jsonfile "$bal")" || return 2
  jq -n -c --arg now "$cut_ts" --arg ver "${cut_version:-}" --arg repo "${cut_repo:-}" --arg s "$3" --arg kind "${cut_kind:-unknown}" \
    --arg place "${cut_place:-local}" --arg pred "$(cut_marker_get "$mk" predecessor)" --arg at "$at" --arg free "$5" \
    --arg cut "$(cut_marker_get "$mk" cut)" --arg none "$(cut_marker_get "$mk" none)" \
    --argjson incomplete "$(cut_incomplete "$mk")" --argjson saved "$saved" --argjson boxes "$boxes" --argjson holds "$h" --argjson needs "$needs" --argjson scan "$scan" \
    --slurpfile balf "$bf" --argjson "done" "$4" --args '$balf[0] as $bal | '"$cut_v2_jq"'def ep: .[0:19] + "Z" | fromdate;
    ($free != "" and $at != "") as $timed
    | {v: 1, at: $now, playbookVersion: (if $ver == "" then null else $ver end), repo: (if $repo == "" then null else $repo end),
     session: $s, kind: $kind, place: $place, cut: $cut, predecessor: (if $pred == "" then null else $pred end),
     boundaryUuid: null, boundaryAt: (if $at == "" then null else $at end), freeAt: (if $free == "" then null else $free end),
     trigger: null, preTokens: null, postTokens: null, saved: $saved, cursorGap: null, boxes: $boxes,
     lock: {denials: ($scan.denials // null), valve: ($scan.valve // false), stopHolds: $holds, needs: $needs},
     secondsToFree: (if $timed then ($free | ep) - ($at | ep) else null end),
     tokens: (if $timed and $scan != null then $scan.tokens else null end), hook: "ran", done: $done,
     alarm: ((if $saved then [] else ["not-saved"] end) + (if ($scan.valve // false) then ["valve"] else [] end)
       + (if $incomplete then ["restore-incomplete"] else [] end)),
     notChecked: $ARGS.positional} | if $none != "" then .reason = $none else . end
     | if $bal != null then cut_v2($bal) else . end' ${nc[@]+"${nc[@]}"} | tr -d '\r'
  rc=${PIPESTATUS[0]}; rm -f "$bf"; return "$rc"
}

# A JSON value through a file: a balance with the keys of a long history is too long for a command line.
cut_jsonfile() { # JSON -> path of a temp file holding it, on stdout
  local f; f="$(hook_mktemp cut-json)" || return 2
  printf '%s' "$1" > "$f" && printf '%s' "$f"
}

# The report of a save (question 1916 a): the cut's list and its balance, at the time of the save; the fields of its
# self-check (ww3d/playbook#750, decision 5: check, oldestOpenAt, ownOpen) come as a JSON file.
cut_save() { # session, list (view), cuts file, project root [, self-check fields file]
  local bal bf line ef; bal="$(cutlist_balance "$2")" || return 2
  # The self-check fields go by file: their keys pass no Windows command line (ww3d/playbook#750).
  ef="$(hook_mktemp cut-ex)" || return 2
  if [ -s "${5:-}" ]; then tr -d '\r' < "$5" > "$ef"; else echo '{}' > "$ef"; fi
  cut_facts "$4" "$1"; cut_now
  bf="$(cut_jsonfile "$bal")" || return 2
  line="$(jq -n -c --arg now "$cut_ts" --arg ver "${cut_version:-}" --arg repo "${cut_repo:-}" --arg s "$1" \
    --arg kind "${cut_kind:-unknown}" --arg place "${cut_place:-local}" --slurpfile balf "$bf" --slurpfile exf "$ef" '$balf[0] as $bal | $exf[0] as $ex | '"$cut_v2_jq"'
    {at: $now, playbookVersion: (if $ver == "" then null else $ver end), repo: (if $repo == "" then null else $repo end),
     session: $s, kind: $kind, place: $place, cut: "save", hook: "ran", done: true, alarm: [], notChecked: []} | cut_v2($bal) + $ex' | tr -d '\r')"
  rm -f "$bf" "$ef"
  cut_append_one "$3" "$line" || return 2
  # The send budget counts from here: the save ran before it.
  cut_t0="${EPOCHREALTIME/[.,]/}"; cut_send "$3"
}

# The session's kind as remind-before-compact.sh wrote it (third field of its state).
cut_kind_of() { # session -> global cut_kind, unknown where none stands
  local _a _b k=""
  [ ! -r "$cut_gate/$1-remind-state" ] || read -r _a _b k _ < "$cut_gate/$1-remind-state" 2>/dev/null || true
  cut_kind=unknown; [[ ! $k =~ ^[a-z]+$ ]] || cut_kind="$k"
}

# The marker's line (done true with freeAt now; undone: false) and every main boundary since the last reported one
# without a line (hook none), from one pass over the transcript; then lastCutUuid/lastCutLine in the state
# file, then the channel. Needs jq.
cut_report() { # mode (done|undone|scan), transcript, session, state file, cuts file
  local mode="$1" tx="$2" session="$3" state="$4" cuts="$5" marker="$cut_gate/$3-cut-pending"
  local free="" d=false u="" c="" ca="" k n s mi=-1 b start mk=null nc inc=false ids='{}' cid="" pu=""
  command -v jq >/dev/null 2>&1 || return 2
  # The turn end wrote this marker's line already: it stays only to hold the start of the next save.
  ! { [ -f "$marker" ] && [ "$(cut_marker_get "$marker" reported)" = 1 ]; } || marker=""
  # A marker there that cannot be read fails the report: no line without it, and the caller keeps it
  # (ww3d/playbook#764).
  [ "$mode" = scan ] || [ -z "$marker" ] || [ ! -e "$marker" ] || { : < "$marker"; } 2>/dev/null \
    || { echo "cannot read $marker" >&2; return 2; }
  cut_now; [ "$mode" != "done" ] || { free="$cut_ts"; d=true; }
  if [ "$mode" != scan ] && [ -r "$marker" ]; then
    inc="$(cut_incomplete "$marker")"
    # A restore that never ended leaves nothing to be done with.
    ! cut_pending "$marker" || { free=""; d=false; }
    # What names the restore hook's line to the report that completes it, and to a receiver without a boundary.
    cid="$(cut_marker_get "$marker" cutId)"
    [ -z "$cid" ] || ids="$(jq -n -c --arg id "$cid" --arg at "$(cut_marker_get "$marker" cutAt)" \
      --arg t "$(cut_marker_get "$marker" transcript)" '{cutId: $id, cutAt: $at, transcript: $t}' | tr -d '\r')"
  fi
  if [ -z "$tx" ] || [ ! -r "$tx" ]; then
    if [ "$mode" != scan ] && [ -r "$marker" ]; then
      if [[ $(cut_marker_get "$marker" cut) =~ ^(switch|clear)$ ]]; then cut_append_one "$cuts" "$(cut_switch "$marker" "" "$session" "$d" "$free")"
      else cut_append_one "$cuts" "$(cut_unreadable "$session" "$d" "$inc" | jq -c --argjson ids "$ids" '. + $ids' | tr -d '\r')"
      fi || return 2
    fi
    cut_send "$cuts"
    return 0
  fi
  cut_index "$tx"; n=${#cut_bl[@]}
  [ ! -r "$state" ] || { IFS= read -r u; IFS= read -r c; IFS= read -r ca; } \
    <<< "$(jq -r '(.lastCutUuid // ""), (.cursor.line // "" | tostring), (.checkedAt // "")' 2>/dev/null < "$state" | tr -d '\r')" || true
  # Silent cuts: after the last reported boundary, else after the cursor, else from the first.
  s=-1
  if [ -n "$u" ]; then for k in "${!cut_bu[@]}"; do [ "${cut_bu[$k]}" != "$u" ] || s=$((k + 1)); done; fi
  local reported=$(( s < 0 ? 0 : s )) # boundaries before this index are reported already
  if [ "$s" -lt 0 ]; then
    s=0
    if [[ $c =~ ^[0-9]+$ ]]; then s=$n; for k in "${!cut_bl[@]}"; do [ "${cut_bl[$k]}" -le "$c" ] || { s=$k; break; }; done; fi
  fi
  if [ "$mode" != scan ] && [ -r "$marker" ] && [[ $(cut_marker_get "$marker" cut) =~ ^(switch|clear)$ ]]; then
    cut_append_one "$cuts" "$(cut_switch "$marker" "$tx" "$session" "$d" "$free")" || return 2
  elif [ "$mode" != scan ] && [ -r "$marker" ]; then
    # The marker's boundary: the first main one not reported yet, after its line count `from` (20 lines of slack)
    # and not older than the marker. The hook runs before the harness writes and stamps the boundary (held by the
    # test `marker: an older boundary is not its own`), so a boundary before `at` is an earlier cut.
    b="$(cut_marker_get "$marker" from)"; [[ $b =~ ^[0-9]+$ ]] || b=0; b=$((b > 20 ? b - 19 : 1))
    local mat; mat="$(cut_marker_get "$marker" at)"; mat="${mat:0:19}"
    # The boundary the line of this cut holds already is its own, reported or not.
    [ -z "$cid" ] || [ ! -r "$cuts" ] || pu="$(jq -r --arg id "$cid" 'select(.cutId == $id) | .boundaryUuid // empty' 2>/dev/null < "$cuts" | tr -d '\r' | tail -n 1)"
    for k in "${!cut_bl[@]}"; do
      if { [ "$k" -ge "$reported" ] || [ "${cut_bu[$k]}" = "$pu" ]; } && [ "${cut_bl[$k]}" -ge "$b" ] && { [ -z "$mat" ] || [[ ! ${cut_bt[$k]:0:19} < $mat ]]; }; then mi=$k; break; fi
    done
    if [ "$mi" -ge 0 ]; then
      local rf h=0 boxes=null bal=null needs
      rf="$(cut_marker_get "$marker" restore)"; h="$(cut_marker_get "$marker" stopHolds)"; [[ $h =~ ^[0-9]+$ ]] || h=0
      needs="$(cut_needs "$marker" "${cut_bt[$mi]}" "$session")"
      nc='[]'; if [ -n "$rf" ] && [ -r "$rf" ]; then { boxes="$(cut_boxes "$rf")" && bal="$(cut_balance "$rf")"; } || return 2; else nc='["restore"]'; fi
      mk="{\"free\":\"$free\",\"done\":$d,\"boxes\":$boxes,\"bal\":$bal,\"holds\":$h,\"needs\":$needs,\"nc\":$nc,\"incomplete\":$inc,\"ids\":$ids}"
    else
      # Without its boundary the line still carries the balance of the cut's list (check, restoreBytes, oldestOpenAt,
      # the old open ones and the receipt).
      # The balance through a file, as above: the keys of a long history outgrow the command line (ww3d/playbook#764).
      local rfb balb=null bfb arc; rfb="$(cut_marker_get "$marker" restore)"
      [ -z "$rfb" ] || [ ! -r "$rfb" ] || balb="$(cut_balance "$rfb")" || return 2
      bfb="$(cut_jsonfile "${balb:-null}")" || return 2
      cut_append_one "$cuts" "$(cut_unreadable "$session" "$d" "$inc" \
        | jq -c --argjson ids "$ids" --slurpfile bal "$bfb" '.alarm -= ["transcript-unreadable"] | .notChecked = ["boundary"]
          | . + $ids + ($bal[0] // {} | with_entries(select(.key | IN("check", "restoreBytes", "oldestOpenAt", "ownOpen", "expired", "openOld",
            "oldestOldAt", "oldHuman", "handedBytes", "handedSha256", "read", "captured", "closed", "foldMismatch", "stateBytes",
            "packedLists"))))' \
        | tr -d '\r')"; arc=$?
      rm -f "$bfb"; [ "$arc" -eq 0 ] || return 2
    fi
  fi
  start=$s; [ "$mi" -lt 0 ] || [ "$mi" -ge "$start" ] || start=$mi
  if [ "$start" -lt "$n" ]; then
    local min=$(( s < n ? cut_bl[s] : cut_bl[n - 1] + 1 )) prev="" muuid="" cursor=null
    [ "$mi" -lt 0 ] || muuid="${cut_bu[$mi]}"; [[ ! $c =~ ^[0-9]+$ ]] || cursor=$c
    [ "$start" -eq 0 ] || prev="${cut_bt[$((start - 1))]}"
    # The range goes through a file: a pipe into a native jq for Windows costs ten times the read.
    local out part="$cuts.part.$$" q
    # The part is the unmasked transcript: it goes on every way out, the TERM of `timeout 10` included.
    printf -v q '%q' "$part"
    # shellcheck disable=SC2064 # the path expands now, quoted by %q: the local is gone when an EXIT trap runs
    { trap "rm -f -- $q $q.mk" EXIT; trap "rm -f -- $q $q.mk; exit 143" TERM INT; }
    # The marker's extras through a file too: a balance with the keys of a long history is too long for a command line.
    { printf '%s' "$mk" > "$part.mk" && tail -c +$((cut_bb[start] + 1)) "$tx" > "$part"; } 2>/dev/null \
      || { rm -f "$part" "$part.mk"; trap - EXIT TERM INT; return 2; }
    out="$(jq -R -n -c --arg mode live --argjson start "${cut_bl[$start]}" \
      --arg prevAt "$prev" --argjson minLine "$min" --arg muuid "$muuid" --slurpfile mkf "$part.mk" \
      --arg checked "$ca" --argjson cursor "$cursor" --arg cutoff "$free" \
      --arg ver "${cut_version:-}" --arg repo "${cut_repo:-}" --arg session "$session" --arg kind "${cut_kind:-unknown}" \
      --arg place "${cut_place:-local}" --arg now "$cut_ts" "\$mkf[0] as \$mk | $cut_scan_jq" "$part" | tr -d '\r')" \
      || { rm -f "$part" "$part.mk"; trap - EXIT TERM INT; return 2; }
    rm -f "$part" "$part.mk"; trap - EXIT TERM INT
    cut_append "$cuts" "$out" || return 2
    if [ "${cut_bu[$((n - 1))]}" != "$u" ]; then
      local cur='{}'; [ ! -r "$state" ] || cur="$(< "$state")"
      if jq -c --arg u "${cut_bu[$((n - 1))]}" --argjson l "${cut_bl[$((n - 1))]}" \
        '. + {lastCutUuid: $u, lastCutLine: $l}' <<< "$cur" > "$state.tmp" 2>/dev/null; then mv -f "$state.tmp" "$state"; fi
    fi
  fi
  cut_send "$cuts"
  return 0
}

# Replay: one line per main boundary of each transcript, from the transcript alone in one pass; nothing written.
cut_replay() { # transcripts...
  local tx s out cwd map
  cut_where
  for tx in "$@"; do
    [ -r "$tx" ] || { echo "transcript not readable: $tx" >&2; continue; }
    s="${tx##*/}"; s="${s%.jsonl}"; cut_kind_of "$s"; cut_now
    out="$(jq -R -n -c --arg mode replay --argjson start 1 --arg prevAt "" --argjson minLine 0 --arg muuid "" --argjson mk null \
      --arg checked "" --argjson cursor null --arg cutoff "" --arg ver "" --arg repo "" --arg session "$s" \
      --arg kind "$cut_kind" --arg place "${cut_place:-local}" --arg now "$cut_ts" "$cut_scan_jq" < "$tx" | tr -d '\r')" \
      || { echo "transcript not read: $tx" >&2; continue; }
    [ -n "$out" ] || continue
    # The repo of each working directory the session ran in.
    map='{}'
    while IFS= read -r cwd; do
      if [ -z "$cwd" ] || [ ! -d "$cwd" ]; then continue; fi
      cut_facts "$cwd" "$s"
      [ -z "$cut_repo" ] || map="$(jq -c --arg k "$cwd" --arg v "$cut_repo" '. + {($k): $v}' <<< "$map" | tr -d '\r')"
    done <<< "$(jq -r '.cwd // empty' <<< "$out" | tr -d '\r' | sort -u)"
    jq -c --argjson map "$map" '.repo = ($map[.cwd // ""] // null) | del(.cwd)' <<< "$out" | tr -d '\r'
  done
}
