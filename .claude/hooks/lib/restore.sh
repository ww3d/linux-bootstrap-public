#!/usr/bin/env bash
# The read files of a restore (ww3d/playbook#750, decision 2), one writer for compaction, /clear and switch:
# <session>-restore.md, at most 10,000 bytes whatever the history and the backlog, and <session>-restore-all.md, the
# whole view of the cut's list. Sourced by lib/state.sh after lib/ticks.sh and lib/cutlist.sh.
#
# restore.md, its sections with their most bytes, heading included: head 600, step and todos 1,200, rule files 600,
# the maintainer's sentences 4,000 (verbatim, the newest that fit; a line names the rest), open entries 3,000 (one
# line each, the self-check's and the restore's own first, then the newest; a line names the rest and how to list
# them), reference 600. Every line of a verbatim entry begins with "> " in both files.

# shellcheck source=SCRIPTDIR/mask.sh
declare -F cut_mask > /dev/null || . "${BASH_SOURCE[0]%/*}/mask.sh"

restore_max_bytes=10000

# shellcheck disable=SC2016 # jq text, not shell
restore_short_jq='
def cut($b): if utf8bytelength <= $b then . else .[0:$b] | until(utf8bytelength <= $b - 3; .[0:-1]) + "..." end;
def b: utf8bytelength;
# The items that fit one after another, newest first; once one does not, the rest are counted. A first item too large
# for the budget stands cut.
def fit($items; $budget): reduce $items[] as $x ({out: [], n: 0, rest: 0, cut: false};
  if .rest == 0 and .n + ($x | b) + 1 <= $budget then .out += [$x] | .n += ($x | b) + 1
  elif .out == [] and .rest == 0 then .out = [$x | cut($budget - 1)] | .n = $budget | .cut = true
  else .rest += 1 end);
def sect($t): [$view | split("\n## ")[] | select(startswith($t + "\n"))] | first // ""
  | sub("^[^\n]*\n"; "") | sub("^\\s+"; "") | sub("\\s+$"; "") | if . == "" then "_none_" else . end;
def quote: split("\n") | map("> " + .) | join("\n");
def first_kind: .kind == "self-check" or .kind == "restore-incomplete" or .kind == "instruction" or .kind == "predecessor";
def input_kind: .kind == "human" or .kind == "open-question" or .kind == "message";
($led[0] // {}) as $led
| [$led[] | select(.state == "open" and (.own | not) and .old == null)] as $open
# The old open inputs stand as one line with their number and age, not one by one (ww3d/playbook#750).
| [$led[] | select(.state == "open" and .old != null)] as $aged
| ([$aged[] | .at | select(. != null)] | min) as $oldest_old
| ([$open[] | select(first_kind)] + ([$open[] | select(first_kind | not)]
    | sort_by((.at // ""), (.id | ltrimstr("K") | tonumber? // 0)) | reverse)) as $order
| ([$open[] | .at | select(. != null)] | min) as $oldest_at
| ([$open[] | select(.at == $oldest_at)] | first) as $oldest
| ([$led[] | select(.state == "open" and .own)] | length) as $own
| ("# \($title)\n\nList of this cut: \($v) - close its boxes there; this file is not updated.\n\nAt most 10,000 bytes,"
   + " the newest first. The whole stand, every message, helper result, carrier change and tool addition verbatim: \($all)"
   + "\n\nClose only with the tool: bash .claude/hooks/ticks.sh close <id or rc key> erledigt <reference> | gelesen <ids> <sentence>"
   + " | ungeprueft <reason> | abgelegt <reason>; a tick by hand counts as open.") as $head
| ($head | if b <= 598 then . else (split("\n\n")[0:2] | join("\n\n")) + "\n\n" + ($head | split("\n\n")[2:] | join(" ") | cut(596 - ((split("\n\n")[0:2] | join("\n\n")) | b))) end) as $head
| "## Step and todos\n\n" as $h1 | "## Rule files to reread\n\n" as $h2
| "## The maintainer'"'"'s sentences since the cursor\n\n" as $h3 | "## Open entries\n\n" as $h4 | "## Reference\n\n" as $h5
| ([$c[] | select(.art == "human" or .art == "open-question")] | sort_by(.l) | reverse
   | map("### L\(.l) \(.ts)\n\n" + ((.full // .text) | quote))) as $sent
| fit($sent; 4000 - ($h3 | b) - 260) as $s
| (if ($sent | length) == 0 then "_none_" else ($s.out | join("\n\n"))
    + (if $s.rest > 0 or $s.cut then "\n\n\($s.rest) older sentences\(if $s.cut then " and the whole of the one cut above" else "" end)"
        + " in \($all), section \"The maintainer'"'"'s sentences since the cursor\"." else "" end) end) as $sents
# The open inputs come from rc'"'"'s book (rc open) where it answered, from the list only where it did not
# (ww3d/playbook#750).
| ($inbox[0] // null) as $ib
| (if $ib == null then [] else [$ib.items | sort_by(.at) | reverse[] | "- \(.key) \(.at[0:16]) \(.text | cut(110))"] end) as $rcl
| fit($rcl; 1400) as $i
| (if $ib == null then [] else [$order[] | select(input_kind)] end) as $hidden
| ([$order[] | select($ib == null or (input_kind | not))
    | "- \(.id) \(.key | sid) \(.kind // "-") \(.at // "-") \(.text | cut(140))"]) as $lines
| fit($lines; 3000 - ($h4 | b) - 800 - $i.n) as $o
| ((if $ib == null then ["Warning: rc open not available (\($why)): the open inputs below are from the lists."]
    else ["Open inputs (rc open, seat \($ib.seat // "-")): \($ib.open) open"
        + (if $ib.oldestAt != null then ", oldest \($ib.oldestAt[0:16])" else "" end)]
      + (if ($rcl | length) > 0 then [($i.out | join("\n"))] else [] end)
      + (if $i.rest > 0 then ["\($i.rest) more: rc open --max-bytes 0"] else [] end)
      + (if ($hidden | length) > 0 then ["\($hidden | length) open inputs of the lists not shown here: bash .claude/hooks/ticks.sh pending"] else [] end)
    end)
   + (if ($lines | length) > 0 then [$o.out | join("\n")] elif $ib == null then ["_none_"] else [] end)
   + (if $o.rest > 0 then ["\($o.rest) more open, oldest since \($oldest.at // "-") (\($oldest.id // "-")): bash .claude/hooks/ticks.sh pending"] else [] end)
   + (if ($aged | length) > 0 then ["\($aged | length) old open, oldest since \($oldest_old // "-"): bash .claude/hooks/ticks.sh pending --old"] else [] end)
   + (if $own > 0 then ["\($own) own sentences open, without a duty: bash .claude/hooks/ticks.sh pending --own"] else [] end)
   + ["Expired own sentences so far: \($expired) in \($exp)"]
   + (if $skipped > 0 then ["Carriers changed since checked: not checked (budget) for \($skipped) carriers: next save"] else [] end)
   | join("\n\n")) as $opens
| [$head,
   $h1 + (sect("Step and todos") | cut(1200 - ($h1 | b) - 2)),
   $h2 + (sect("Rule files to reread") | cut(600 - ($h2 | b) - 2)),
   $h3 + $sents,
   $h4 + ($opens | cut(3000 - ($h4 | b) - 2)),
   ($h5 + "- Whole stand: \($all)\n- List: \($v)\n- Open entries: bash .claude/hooks/ticks.sh pending [--own] [--limit <n>] [--offset <n>]\n- Expired own sentences: \($exp)" | cut(598))]
| join("\n\n") + "\n"
| {text: ., oldestOpenAt: $oldest_at, ownOpen: $own, openOld: ($aged | length), oldestOldAt: $oldest_old}'

# The two read files of a cut and its self-check; the side list is not locked by the caller. Globals in: rs_title,
# rs_skipped (carriers the restore did not check for changes, its budget being short; '' none).
restore_write() { # view, read file, session of the list, session of the history, work folder (cand.jsonl, open.jsonl,
  # the ledger cutlist_build kept there)
  local v="$1" rf="$2" all="${2%.md}-all.md" side rb=0 checks
  side="$(ticks_side "$v")"
  [ -e "$5/cand.jsonl" ] || : > "$5/cand.jsonl"; [ -e "$5/open.jsonl" ] || : > "$5/open.jsonl"
  # Coverage and balance as at a save; a break stands as the first open entry.
  state_self_check "$3" "$4" "$5/cand.jsonl" "$5/open.jsonl" "$5" > "$5/rcheck.json" || echo '{"check": ["not run (read error)"]}' > "$5/rcheck.json"
  checks="$(jq -r '.check | if type == "array" then .[] else empty end' "$5/rcheck.json" | tr -d '\r')" || checks="rcheck.json not read"
  [ -z "$checks" ] || restore_check_box "$side" "$3" "$checks" || return 2
  [ -z "${rs_pbox:-}" ] || restore_first_box "$side" "$3" predecessor "predecessor lists not readable: $rs_pbox" || return 2
  restore_short "$v" "$rf" "$3" "$5" > "$5/short.json" || return 2
  rb="$(jq -j '.text' "$5/short.json" | tr -d '\r' | wc -c | tr -d ' ')"
  if [ "$rb" -gt "$restore_max_bytes" ]; then
    checks="${checks:+$checks$'\n'}restore.md $rb bytes, over $restore_max_bytes"
    restore_check_box "$side" "$3" "restore.md $rb bytes, over $restore_max_bytes" || return 2
    restore_short "$v" "$rf" "$3" "$5" > "$5/short.json" || return 2
  fi
  # The file as it is handed over, and its receipt (ww3d/playbook#750): bytes and SHA-256 of restore.md, the candidates
  # of the piece read and those captured with a key or a pair (state_self_check).
  local hb hs
  jq -j '.text' "$5/short.json" | tr -d '\r' | head -c "$restore_max_bytes" > "$rf.tmp" || return 2
  hb="$(restore_bytes "$rf.tmp")"; hs="$(sha256sum < "$rf.tmp" | cut -d ' ' -f 1)"
  [[ $hb =~ ^[0-9]+$ && $hs =~ ^[0-9a-f]{64}$ ]] || { rm -f "$rf.tmp"; echo "cannot measure $rf.tmp" >&2; return 2; }
  # The cut's line (session-state.sh report) takes these from the list (cutlist_balance).
  # The check lines go by file: 20 keys of a long input pass a Windows command line (ww3d/playbook#750).
  printf '%s' "$checks" > "$5/checks.txt" || { rm -f "$rf.tmp"; return 2; }
  ticks_lock "$side" || { rm -f "$rf.tmp"; return 2; }
  # shellcheck disable=SC2094 # ticks_write replaces the file only after jq has read all of it
  jq --slurpfile s "$5/short.json" --slurpfile c "$5/rcheck.json" --rawfile checks "$5/checks.txt" --argjson rb "$rb" \
    --argjson hb "${hb:-0}" --arg hs "$hs" '$s[0] as $s | $c[0] as $c
    | .check = (if $checks == "" then "ok" else ($checks | split("\n")) end) | .restoreBytes = $rb
    | .oldestOpenAt = $s.oldestOpenAt | .ownOpen = $s.ownOpen | .openOld = $s.openOld | .oldestOldAt = $s.oldestOldAt
    | .handedBytes = $hb | .handedSha256 = $hs | .read = ($c.read // null) | .captured = ($c.captured // null)' < "$side" \
    | ticks_write "$side"; local rc=$?
  ticks_unlock; [ "$rc" -eq 0 ] || { rm -f "$rf.tmp"; return 2; }
  # The receipt line beside it, around the open count the hint adds: restore_receipt needs no process.
  jq -nr --arg now "$(ticks_now)" --slurpfile s "$5/short.json" --slurpfile c "$5/rcheck.json" --rawfile checks "$5/checks.txt" \
    --argjson hb "${hb:-0}" "$restore_receipt_jq"'
    $s[0] as $s | $c[0] as $c | {check: (if $checks == "" then "ok" else ($checks | split("\n")) end), handedBytes: $hb,
      read: ($c.read // null), captured: ($c.captured // null), oldestOpenAt: $s.oldestOpenAt, openOld: $s.openOld,
      oldestOldAt: $s.oldestOldAt} | receipt' > "$5/receipt.txt" 2>/dev/null || rm -f "$5/receipt.txt"
  cutlist_read_file "$v" "$all" || { rm -f "$rf.tmp"; return 2; }
  mv -f "$rf.tmp" "$rf" || { rm -f "$rf.tmp"; echo "cannot replace $rf" >&2; return 2; }
}
# The receipt of a handover as one line for the hint after a cut (ww3d/playbook#750), from the list of the cut as
# restore_write left it: "Handover ok: <bytes>/10,000 bytes, <captured>/<read> captured, balance ok, <n> open, oldest
# <age>". receipt: the line before the open count and the one after it.
# shellcheck disable=SC2016 # jq text, not shell
restore_receipt_jq='
  # The list writes its times as YYYY-MM-DDTHHMMZ, a transcript as ISO with seconds.
  def age: if . == null then "-" else ((($now | fromdateiso8601)
    - (sub("[.][0-9]+Z$"; "Z") | sub("T(?<h>[0-9]{2})(?<m>[0-9]{2})Z$"; "T\(.h):\(.m):00Z") | fromdateiso8601)) / 3600
    | floor | if . < 1 then "under 1 h" else "\(.) h" end) end;
  def receipt: (.check == "ok") as $ok
    | "Handover \(if $ok then "ok" else "with a break" end): \(.handedBytes // "-")/10,000 bytes, \(.captured // "-")/\(.read // "-") captured, balance \(if $ok then "ok" else "broken" end), ",
      " open, oldest \(.oldestOpenAt | age)"
      + (if (.openOld // 0) > 0 then ", \(.openOld) old open since \(.oldestOldAt // "-")" else "" end);'
# Where restore_write left receipt.txt in the work folder, that small file is read in place of the list.
restore_receipt() { # view ('' with a receipt file), open entries [, receipt.txt]
  local a="" b="" out
  if [ -n "${3:-}" ] && [ -s "$3" ]; then { IFS= read -r a; IFS= read -r b; } < "$3"
  else out="$(jq -r --arg now "$(ticks_now)" "$restore_receipt_jq"' receipt' < "$(ticks_side "$1")" 2>/dev/null)"
    case "$out" in *$'\n'*) a="${out%%$'\n'*}"; b="${out#*$'\n'}" ;; esac; fi
  if [ -n "$a" ]; then printf '%s%s%s\n' "${a%$'\r'}" "$2" "${b%$'\r'}"
  else echo "Handover not checked: the list of this cut is not readable"; fi
}
restore_short() { # view, read file, session of the list, work folder
  local all="${2%.md}-all.md" exp expired=0
  exp="$(cutlist_dir "$3")/expired.md"; [ ! -r "$exp" ] || expired="$(grep -c '^- ' "$exp" | tr -d '\r')"
  # The list the ledger is of beside it, for restore_open_count.
  rm -f "$4/ledger.for"; ticks_ledger_file "$4/ledger.json" "$3" || return 2
  # shellcheck disable=SC2154 # ticks_ledger_in is set by ticks_ledger_file (lib/ticks.sh)
  [ ${#ticks_ledger_in[@]} -ne 1 ] || printf '%s' "${ticks_ledger_in[0]}" > "$4/ledger.for"
  # The open inputs of rc's book; where rc gives none, the file is empty and the reason stands in the section.
  local why=""
  # shellcheck disable=SC2154 # inbox_why is set by lib/inbox.sh
  if ! inbox_open_json "$4/inbox.json"; then why="$inbox_why"; : > "$4/inbox.json"; fi
  # shellcheck disable=SC2154 # ticks_state_jq is set by lib/ticks.sh
  # shellcheck disable=SC2094 # ticks_write replaces the file only after jq has read all of it
  jq -nRs --slurpfile led "$4/ledger.json" --slurpfile c "$4/cand.jsonl" --arg title "${rs_title:-Restore}" \
    --slurpfile inbox "$4/inbox.json" --arg why "$why" \
    --arg v "$1" --arg all "$all" --arg exp "$exp" --argjson expired "${expired:-0}" --argjson skipped "${rs_skipped:-0}" \
    "input as \$view | $ticks_state_jq$restore_short_jq" < "$1" | tr -d '\r' | cut_mask
}
# The open entries of the session as ticks_count gives them, from the ledger restore_short left in the work folder
# while the session's newest list is still the one it is of: ticks_count reads a list of megabytes once more.
restore_open_count() { # session, work folder
  local lf="" v
  [ -s "$2/ledger.json" ] && [ -s "$2/ledger.for" ] && IFS= read -r lf < "$2/ledger.for"
  v="$(cutlist_latest "$1")"
  if [ -n "$lf" ] && [ -n "$v" ] && [ "$(ticks_side "$v")" = "$lf" ]; then
    jq '[.[] | select(.state == "open" and .own == false and .old == null)] | length' "$2/ledger.json" | tr -d '\r'
  else ticks_count "$1"; fi
}
# A box of the restore itself as an open box of the list, before every other: a break of the self-check (key
# <session>:self-check) or the predecessor's lists not read (<session>:predecessor), one per key and list.
restore_first_box() { # side list, session, kind, title
  # A title of long keys passes no command line.
  local tf; tf="$(hook_mktemp rbox-title)" && printf '%s' "$4" > "$tf" || return 2
  ticks_lock "$1" || { rm -f "$tf"; return 2; }
  # shellcheck disable=SC2094 # ticks_write replaces the file only after jq has read all of it
  jq --arg k "$2:$3" --arg kind "$3" --rawfile t "$tf" '
    if any(.boxes[]; .key == $k) then (.boxes[] | select(.key == $k)) |= (.title = $t | .core = $t)
    else .boxes = [{id: "K\((.boxes | map(.id | ltrimstr("K") | tonumber? // 0) | max // 0) + 1)", key: $k,
      title: $t, rule: "core", core: $t, kind: $kind}] + .boxes | .openBefore = ((.openBefore // 0) + 1) end' < "$1" \
    | ticks_write "$1"; local rc=$? d
  # A new box enters the event log as created (ww3d/playbook#750); a title changed on a known one is no transition.
  d="$(ticks_events_dir "$1")"
  # shellcheck disable=SC2154 # ticks_events_def is set by lib/ticks.sh
  if [ "$rc" -eq 0 ] && [ -n "$d" ] && ! grep -qsF "\"key\":\"$2:$3\"" "$d/events.jsonl"; then
    jq -c --arg k "$2:$3" --arg sess "${d##*/}" --arg cut "${TICKS_CUT_ID:-}" --arg list "$(basename "${1%.json}")" \
      --arg now "$(ticks_now)" "$ticks_events_def"' .boxes[] | select(.key == $k) | ev(.; "created"; null; $now)' < "$1" \
      | tr -d '\r' >> "$d/events.jsonl" || { echo "cannot write $d/events.jsonl" >&2; rc=2; }
  fi
  rm -f "$tf"; ticks_unlock; return "$rc"
}
restore_check_box() { # side list, session, text of the breaks
  restore_first_box "$1" "$2" self-check "self-check: $(printf '%s' "$3" | tr '\n' ';' | sed 's/;$//; s/;/; /g')"
}
# Where the list could not be written: the plain file becomes the whole stand, and restore.md its first 9,000 bytes up
# to a line end, with a line naming it; the whole one is the list of the tick tool then.
restore_plain() { # plain file, read file
  local all="${2%.md}-all.md"
  mv -f "$1" "$all" || return 2
  { head -c 9000 "$all" | sed '$d'
    printf '\n\nCut at 9,000 bytes: the list of this cut was not written in time. The whole file: %s\n' "$all"; } > "$2.tmp" \
    && mv -f "$2.tmp" "$2"
}
# The hint's size of a read file.
restore_bytes() { wc -c < "$1" 2>/dev/null | tr -d ' ' || echo 0; } # file
