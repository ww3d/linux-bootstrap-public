# shellcheck shell=bash
# shellcheck disable=SC2154 # ticks_state_jq and ticks_ledger_def come from lib/ticks.sh, which sources this file
# Sourced by lib/ticks.sh, never run: the list of each cut (ww3d/playbook#727).
# Every cut - a save, the restore after a compaction, restore --from - writes its own list
# <project>/.agent/state/ticks/<session>/cut-<n>.md with its side list; no run overwrites or deletes an earlier one.
# A new list begins with every box of the session's last list that did not end (open or "[u]"), under the same key,
# after restore --from also with those of the predecessor's last list. A box ended with evidence, read or set aside
# (abgelegt) stands in no later list. The side list of a cut adds: cut, holder (the session), source (save, compact,
# switch), closedKeys, openBefore, repaired, ownUnexamined, holds, holdSeq, byTool; a box adds hops.

cutlist_dir() { printf '%s/.agent/state/ticks/%s' "$(ticks_project)" "$1"; } # session -> its folder
# The number of a list into the global cutlist_num, exit 1 for a name without one: the loops over a folder of a few
# hundred lists take it without a subshell, which costs about 10 ms each under Windows (ww3d/playbook#750).
cutlist_num() { cutlist_num="${1##*/cut-}"; cutlist_num="${cutlist_num%.*}"; [[ $cutlist_num =~ ^[0-9]+$ ]]; } # view
cutlist_n() { cutlist_num "$1" && printf '%s' "$cutlist_num"; } # view -> n
# The view of the newest list in a folder of cut lists, or of a session, nothing without one.
cutlist_latest() { cutlist_latest_in "$(cutlist_dir "$1")"; } # session
cutlist_latest_in() { cutlist_latest_set "$1"; printf '%s' "$cutlist_latest_out"; } # folder
cutlist_latest_set() { # folder -> global cutlist_latest_out, without a subshell
  # The numbers are cut from the names as one array and only the highest one's size is read: a test of each of a few
  # hundred files takes 50 ms under Windows (ww3d/playbook#750). An empty side list is skipped for the next highest.
  local n best skip=" " a; cutlist_latest_out=""
  a=("$1"/cut-*.json); a=("${a[@]##*/cut-}"); a=("${a[@]%.json}")
  while :; do
    best=0
    for n in "${a[@]}"; do [[ $n =~ ^[0-9]+$ ]] && [ "$n" -gt "$best" ] && [[ $skip != *" $n "* ]] && best=$n; done
    [ "$best" != 0 ] || return 0
    [ -s "$1/cut-$best.json" ] && { cutlist_latest_out="$1/cut-$best.md"; return 0; }
    skip="$skip$best "
  done
}
# A new number: its side list is made empty at once (noclobber), so no other run takes it. The view on stdout.
cutlist_reserve() { # session
  local d; d="$(cutlist_dir "$1")"; mkdir -p "$d" || return 2
  local f n=1
  for f in "$d"/cut-*.json; do cutlist_num "$f" && [ "$cutlist_num" -ge "$n" ] && n=$((10#$cutlist_num + 1)); done
  until (set -C; : > "$d/cut-$n.json") 2>/dev/null; do n=$((n + 1)); [ "$n" -lt 1000000 ] || return 2; done
  printf '%s/cut-%s.md' "$d" "$n"
}

# The spec of a cut from the builder's spec and the lists before it ($olds, each with its state): boxes whose key
# ended there are left out, boxes that did not end come along (hops + 1), a box the carriers of this cut hold
# ($held: key -> carrier) is closed by the tool. Three outputs: the spec, the old side list ticks_open keeps journals
# from, the keys cutlist_repair needs.
# shellcheck disable=SC2016 # jq text, not shell
cutlist_carry_jq='
  ($olds | map(with_state)) as $os
  | [$os | to_entries[] | .key as $i | .value as $l | $l.boxes[]
      | . + {oid: "o\($i)-\(.id)", lcreated: $l.created, ck: (.key | ckey)}] as $ob
  | ((([$os[] | .closedKeys // []] | add // []) | map(ckey)) + [$ob[] | select(.state == "x") | .ck] | unique) as $closed
  | (reduce $closed[] as $k ({}; .[$k] = true)) as $isclosed
  | (reduce ($ob[] | select(.state != "x")) as $b ({}; if .[$b.ck] == null then .[$b.ck] = $b else . end)) as $carry
  | ([.sections[]?.title]) as $secs
  # A changed carrier, a missing instruction and an incomplete restore keep one key per session (question 1917 a):
  # their fresh box is a new event, never one closed before. One box per key (decision 6): a piece read twice adds none.
  | .boxes = [.boxes[] | (.key | ckey) as $k | select(.kind == "changed" or .kind == "instruction" or .kind == "restore-incomplete"
        or ($isclosed[$k] | not))
      | if $carry[$k] != null then .hops = (($carry[$k].hops // 0) + 1) else . end]
  | .boxes |= (reduce .[] as $b ({seen: {}, out: []}; ($b.key | ckey) as $k
      | if .seen[$k] then . else .seen[$k] = true | .out += [$b] end) | .out)
  # An earlier closing of that key reaches it only for the same event (the times of the changes, the cut of the
  # missing instruction): a new event starts without the journal of the lists before it.
  | def ev: if .kind == "changed" then [.changes[]?.at] | sort else .event // null end;
    ([.boxes[] | select(.kind == "changed" or .kind == "instruction" or .kind == "restore-incomplete") | . as $b | ($b | ev) as $v
      | select(any($ob[] | select(.key == $b.key) | ev; . == $v) | not) | .key]) as $fresh
  | (reduce .boxes[] as $b ({}; .[$b.key | ckey] = true)) as $have
  | .boxes += [$carry[] | select($have[.ck] | not)
      | {key, title, carriers, lines, closeWith, rule, core, kind, event, judged, answer, seat, dlv, old, at: (.at // .lcreated),
         hops: ((.hops // 0) + 1), changes: [.changes[]? | del(.id)],
         section: (.section as $sc | if ($sc != null and ($secs | index($sc))) then $sc
           elif ($secs | index("History without a carrier")) and .kind != "changed" then "History without a carrier"
           elif ($secs | index("Carriers changed since checked")) and .kind == "changed" then "Carriers changed since checked"
           else null end)}
      | with_entries(select(.value != null))]
  | .closedKeys = $closed | .cut = $n | .holder = $s | .source = $src
  | ., {boxes: [$ob[] | select(.key as $k | $fresh | index($k) | not) | {id: .oid, key}],
      journal: [$os | to_entries[] | .key as $i | .value.journal[] | .box = "o\($i)-\(.box)"]},
    [$carry | keys[]]'

# Write the list of a cut. olds: the side lists before it (the session's last one, the predecessor's), held: a JSON
# file {key: carrier} of carried boxes a carrier of this cut holds (may be missing), unexamined: own sentences the
# reading gave no kind. Exit 2 when the list was not written; the reserved number stays empty then.
cutlist_build() { # view, builder spec file, session, source, held file, unexamined, olds...
  local view="$1" spec="$2" s="$3" src="$4" held="$5" un="$6" side d; shift 6
  side="$(ticks_side "$view")"; d="$(hook_mktemp -d cutlist)" || return 2
  local olds=() o; for o in "$@"; do [ -n "$o" ] && [ -s "$o" ] && ticks_holds .boxes "$o" && olds+=("$o"); done
  { if [ ${#olds[@]} -gt 0 ]; then jq -s . "${olds[@]}"; else echo '[]'; fi; } > "$d/olds.json" || { rm -rf "$d"; return 2; }
  # One jq gives the three parts, each on a line; a jq per part read the whole carry once more.
  jq -c --slurpfile olds "$d/olds.json" --argjson n "$(cutlist_n "$view")" --arg s "$s" --arg src "$src" \
    "$ticks_state_jq"' $olds[0] as $olds | '"$cutlist_carry_jq" "$spec" > "$d/carry.jsonl" || { rm -rf "$d"; return 2; }
  if ! { sed -n 1p "$d/carry.jsonl" > "$d/spec.json" && sed -n 2p "$d/carry.jsonl" > "$d/old.json" \
    && sed -n 3p "$d/carry.jsonl" > "$d/must.json"; }; then
    rm -rf "$d"; return 2
  fi
  ticks_open "$view" "$d/spec.json" "$d/old.json" || { rm -rf "$d"; return 2; }
  [ -s "${held:-}" ] || held="$d/none.json"; [ -s "$held" ] || echo '{}' > "$held"
  # The steps run in one jq and the list is written once at their end: each jq reads a list of megabytes anew, each
  # write renders its view anew (ww3d/playbook#750). The second repair runs only where the session has older lists.
  local rc all=false
  cutlist_repair_all "$side" "$s" "$d" "${cutlist_keep:-}"; rc=$?
  [ "$rc" -le 1 ] || { rm -rf "$d"; return 2; }
  if [ "$rc" -eq 0 ]; then all=true; else echo '[]' > "$d/must-all.json"; echo '[]' > "$d/olds-all.json"; fi
  # A save expires own sentences between the steps and the opening count, through a file of its own.
  # cutlist_keys, a file of the report's keys (state_cut_keys), sets them at the end.
  local fin=true keys="${cutlist_keys:-}" withkeys=true st="${cutlist_settle:-}"; [ "$src" != save ] || fin=false
  [ -n "$keys" ] || { keys="$d/no-keys.json"; withkeys=false; echo '[]' > "$keys"; }
  [ -s "$st" ] || { st="$d/no-calls.json"; echo '{"answered":{},"sent":{}}' > "$st"; }
  # The event log (ww3d/playbook#750, decision 16): the journal after ticks_open, the keys taken over from a list of
  # another session, and on a folder's first log every carried box as backfilled. The last jq writes the list as its
  # first line and the events after it, so a list of megabytes is read no extra time.
  local from foreign=() o ev ef; from="$(ticks_journal_max "$side")"; ev="${side%/*}/events.jsonl"
  ef=false; [ -e "$ev" ] || ef=true
  for o in ${olds[@]+"${olds[@]}"}; do [ "${o%/*}" = "${side%/*}" ] || foreign+=("$o"); done
  if [ ${#foreign[@]} -gt 0 ]; then jq -n "$ticks_state_jq"' reduce (inputs | .boxes[].key | ckey) as $k ({}; .[$k] = true)' \
    "${foreign[@]}" > "$d/foreign.json"; else echo '{}' > "$d/foreign.json"; fi || { rm -rf "$d"; return 2; }
  local fins="$cutlist_steps_jq $ticks_events_def $cutlist_events_jq"
  local evargs=(--argjson from "${from:-0}" --slurpfile fk "$d/foreign.json" --argjson first "$ef" --arg sess "$s"
    --arg cut "${TICKS_CUT_ID:-}" --arg list "$(basename "$view" .md)")
  jq -c --slurpfile must "$d/must.json" --slurpfile olds "$d/olds.json" --slurpfile mall "$d/must-all.json" \
    --slurpfile oall "$d/olds-all.json" --argjson all "$all" --slurpfile h "$held" --arg now "$(ticks_now)" \
    --argjson fin "$fin" --argjson u "${un:-0}" --slurpfile k "$keys" --argjson wk "$withkeys" --slurpfile st "$st" \
    "${evargs[@]}" "$fins"'
      repair($must[0]; $olds[0]) | if $all then repair($mall[0]; $oall[0]) else . end | close_held($h[0]; $now)
      | if $fin then opened($u) | if $wk then .keys = $k[0] else . end | finish($from; $fk[0]; $first)
        else settle($st[0]; $now) | age($now) end' "$side" > "$d/w.jsonl" || { rm -rf "$d"; return 2; }
  if [ "$fin" = false ]; then
    { cutlist_expire "$d/w.jsonl" "$d/expired.add" "$d" > "$d/w4.json" \
      && jq -c --argjson u "${un:-0}" --slurpfile k "$keys" --argjson wk "$withkeys" --arg now "$(ticks_now)" \
        "${evargs[@]}" "$fins"' opened($u) | if $wk then .keys = $k[0] else . end | finish($from; $fk[0]; $first)' \
        "$d/w4.json" > "$d/w.jsonl"; } || { rm -rf "$d"; return 2; }
  fi
  { head -n 1 "$d/w.jsonl" > "$d/w.json" && tail -n +2 "$d/w.jsonl" | tr -d '\r' > "$d/events.add"; } || { rm -rf "$d"; return 2; }
  ticks_write "$side" < "$d/w.json" || { rm -rf "$d"; return 2; }
  # The expired sentences reach expired.md only with the list that closes them: a failed write appends nothing.
  # One that cannot be appended is said and fails the save: the journal holds them as expired already
  # (ww3d/playbook#764). The same for the events of the list.
  [ ! -s "$d/expired.add" ] || cat "$d/expired.add" >> "${side%/*}/expired.md" 2>/dev/null \
    || { echo "cannot write ${side%/*}/expired.md" >&2; rm -rf "$d"; return 2; }
  [ ! -s "$d/events.add" ] || cat "$d/events.add" >> "$ev" 2>/dev/null \
    || { echo "cannot write $ev" >&2; rm -rf "$d"; return 2; }
  rm -rf "$d"
  ticks_register "$view" || return 2
  # The earlier lists of this folder: its newest is read once for all of them.
  local newest=""
  for o in ${olds[@]+"${olds[@]}"}; do
    [ "${o%/*}" = "${side%/*}" ] || continue
    [ -n "$newest" ] || { cutlist_latest_set "${side%/*}"; newest="$cutlist_latest_out"; }
    ticks_register "${o%.json}.md" "$newest" || return 2
  done
}

# Every key that must stand in the list (the boxes of the lists before it that did not end) and does not: the box
# comes from the list before, counted in repaired.
# The steps of cutlist_build after ticks_open as jq functions on the list, so one jq runs them all: repair as above,
# close_held and opened as below.
# shellcheck disable=SC2016 # jq text, not shell
cutlist_steps_jq="$ticks_state_jq"'
  def repair($must; $olds):
    (reduce .boxes[] as $b ({}; .[$b.key | ckey] = true)) as $have | ([$must[] | select($have[.] | not)]) as $miss
    | (reduce ($olds[] | with_state | .boxes[] | select(.state != "x")) as $b ({}; ($b.key | ckey) as $k
        | if .[$k] == null then .[$k] = $b else . end)) as $ob
    | (.boxes | length) as $n0
    | .boxes += [$miss | to_entries[] | (.key + $n0 + 1) as $i | $ob[.value]
        | {id: "K\($i)", key, title, carriers: (.carriers // []), lines: (.lines // []), closeWith: (.closeWith // null),
           changes: [.changes[]? | del(.id)] | to_entries | map(.value + {id: "K\($i).\(.key + 1)"}),
           hops: ((.hops // 0) + 1), repaired: true}
          + ({rule, core, at, kind, event, section, judged, answer, seat, dlv, old} | with_entries(select(.value != null)))]
    | .repaired = (($miss | length) + (.repaired // 0));
  # A carried box a carrier of this cut holds is closed by the tool, the carrier as its evidence and the pair how it
  # was found there: by an id (its delivery number or short id) or by its whole text (state_match_held).
  def close_held($h; $now):
    .journal += [.boxes[] | select($h[.key] != null and (.hops // 0) > 0) | $h[.key] as $v
        | (if ($v | type) == "object" then $v.ref else $v end) as $r
        | {box: .id, how: "done", ref: $r, by: "tool", at: $now, text: "am Traeger \($r) gefunden",
           evidence: ({ok: true, kind: "carrier", ref: $r, at: $now} + if ($v | type) == "object" then {pair: $v.pair} else {} end)}]
    | .journal |= (to_entries | map(.value + {seq: (.key + 1)}));
  # The inputs a save works off once they stood open through three cuts (ww3d/playbook#750, decision 9): after the
  # carriers (close_held), a message its own later call settled (settle), the rest as old open (age).
  def input: (.kind // "") | test("^(human|open-question|message|helper|question|claim)$");
  def due: input and (.hops // 0) >= 3 and .old == null;
  def open_ids: with_state | reduce (.boxes[] | select(.state == "open")) as $b ({}; .[$b.id] = true);
  def said: .core // .title // "";
  def msg_id: said | ((capture("\\[rc . from [^\\]]*?(?<m>msg_[0-9A-Za-z]+)") // capture("rc answer (?<m>msg_[0-9A-Za-z]+)")) | .m) // null;
  # The sender from the header of rc, else from the "<sender>: " a message starts with; a delivery number there is none.
  def sender: said as $t | (($t | capture("\\[rc . from (?<f>[^\\]·\\s]+)"))
      // ($t | capture("^(?<f>[^ :]+): ") | select(.f | startswith("dlv_") | not)) | .f) // null;
  def system_msg: said | test("^rc(-control)?: |\\[rc . from rc(-control)?[ \\]]")
      and test("context passed the compaction mark|Lauf-Wache|unread post for you");
  # $st: {answered: {msg_id: true}, sent: {"<receiver> <id>": true}} of the own calls (state_settle_calls).
  def settle_why($st): if .kind != "message" then null
    elif system_msg then "feste Meldung von rc"
    else msg_id as $m | sender as $f
      | if $m != null and $st.answered[$m] == true then "rc answer \($m)"
        else ([.dlv, $m | select(. != null and $f != null) | select($st.sent["\($f) \(.)"] == true)] | first) as $id
          | if $id != null then "rc send oder report an \($f) nennt \($id)" else null end end end;
  def settle($st; $now): open_ids as $open | (.journal | map(.seq) | max // 0) as $q
    | .journal += ([.boxes[] | select($open[.id] and due) | {id, why: settle_why($st)} | select(.why != null)]
        | to_entries | map({seq: ($q + .key + 1), box: .value.id, how: "done", by: "tool", at: $now, ref: "settled",
            text: "quittiert: \(.value.why)", evidence: {ok: true, kind: "settled", ref: .value.why, at: $now}}));
  # Each sentence of the maintainer among them goes once as a purple card (oldHuman in the cut line).
  def age($now): open_ids as $open
    | .boxes |= map(if $open[.id] and due then .old = $now | .aging = true else . end)
    | .oldHuman = [.boxes[] | select(.aging and (.kind == "human" or .kind == "open-question"))
        | {key, sentence: (said | .[0:400]), at: (.at // null)}];
  # What the list holds at its start, for the balance of the cut.
  def opened($u): . + {openBefore: (.boxes | length), ownUnexamined: $u, holds: 0,
      holdSeq: (.journal | map(.seq) | max // 0), byTool: 0};'
# The list without its marks of this build, then one event per transition of the build (ticks_events_def): created,
# taken over from another session, backfilled (with the seat and number it got), the journal after $from, old.
# shellcheck disable=SC2016 # jq text, not shell
cutlist_events_jq='
  def finish($from; $fk; $first):
    [(.boxes[] | select((.hops // 0) == 0 and (.repaired | not)) | ev(.; "created"; null; $now)),
     (.boxes[] | select((.hops // 0) > 0 and $fk[.key | ckey] == true) | ev(.; "taken"; null; $now)),
     (.boxes[] | select((.hops // 0) > 0 and $fk[.key | ckey] != true and (.backfill == true or $first))
       | ev(.; "backfilled"; {seat: (.seat // null), dlv: (.dlv // null)}; $now)),
     ev_journal($from),
     (.boxes[] | select(.aging == true) | ev(.; "old"; null; $now))] as $ev
    | (.boxes |= map(del(.aging, .backfill))), $ev[];'
cutlist_repair() { # side list, keys file (JSON array), olds file (JSON array of side lists) -> the list on stdout
  jq --slurpfile must "$2" --slurpfile olds "$3" "$cutlist_steps_jq"' repair($must[0]; $olds[0])' "$1"
}

# Every key that did not end in the newest list it stands in, over all earlier lists of the session, stands in the new
# one too (ww3d/playbook#750, decision 5): an entry an older cut dropped comes back here, so the newest list alone
# holds every open key of the session. The lists, oldest first, are read once: the keys that did not end, in the order
# of the ledger, then one list of the box of each key from the newest list where it did not end, all open, then the
# ledger of these lists, which the self-check of the cut continues with its own list (state_self_check). In packets
# (ticks_jq_fold) the state {led, ob} goes from one to the next; the final filter writes the three lines.
# shellcheck disable=SC2016 # jq text, not shell
cutlist_repair_all_jq="$ticks_ledger_def"'
  reduce inputs as $l ({led: ($start.led // {}), ck: {}, ob: ($start.ob // {})}; ($dir + input_filename) as $f
    | ($l | with_state) as $s | ledger_add($l; $s; $f) | .ck as $ck
    | .ob += (reduce ($s.boxes[] | select(.state != "x")) as $b ({}; ({ck: $ck} | ck($b.key)) as $k
        | if .[$k] == null then .[$k] = $b else . end)))
  | {led: ledger_done, ob}'
# shellcheck disable=SC2016 # jq text, not shell
cutlist_repair_all_out='.led as $led
  | [$led | to_entries[] | select(.value.state != "x") | .key], [{boxes: [.ob[]], journal: []}], (select($keep) | $led)'
# The keys into <work folder>/must-all.json and the boxes into olds-all.json, for cutlist_repair; with a keep folder the
# ledger into ledger-olds.json there, the side list it leaves out in ledger-olds.for. Exit 1 where the session has no
# list but this one, 2 on a read error.
cutlist_repair_all() { # side list, session, work folder [, keep folder]
  local lists=() keep=false found
  found="$(ticks_session_lists "$2" | grep -vxF -- "$1")" || true
  [ -z "$found" ] || mapfile -t lists <<< "$found"
  [ ${#lists[@]} -gt 0 ] || return 1
  [ -z "${4:-}" ] || keep=true
  ticks_jq_fold lists "$cutlist_repair_all_jq" "$cutlist_repair_all_out" -nc --argjson keep "$keep" > "$3/all.jsonl" \
    && head -n 1 "$3/all.jsonl" > "$3/must-all.json" && sed -n 2p "$3/all.jsonl" > "$3/olds-all.json" || return 2
  [ -z "${4:-}" ] || { tail -n +3 "$3/all.jsonl" > "$4/ledger-olds.json" && printf '%s' "$1" > "$4/ledger-olds.for"; } || return 2
}


# An own sentence open through three cuts (hops 3) leaves the duty at a save (ww3d/playbook#750, decision 9 (2c)):
# the tool closes it as expired; key, UTC and its whole text go to the file of new lines, which cutlist_build appends
# to expired.md beside the list once the list is written, the weekly sample's source. The list counts them in expired.
cutlist_expire() { # side list, file of the new expired lines, work folder -> the list on stdout
  local new="$3/expire.json"
  # Through a file: a few thousand texts outgrow the Windows command line.
  jq -c "$ticks_state_jq"' with_state | [.boxes[] | select(.state == "open" and own and (.hops // 0) >= 3)]' "$1" > "$new" \
    && jq -r '.[] | "- \(.key) \(.at // "-") \(.kind): \((.core // .title) | gsub("[\r\n]+"; " "))"' "$new" | tr -d '\r' > "$2" \
    && jq --slurpfile x "$new" --arg now "$(ticks_now)" '$x[0] as $x | (.journal | map(.seq) | max // 0) as $q
      | .journal += [$x | to_entries[] | {seq: ($q + .key + 1), box: .value.id, how: "expired", by: "tool", at: $now,
          reason: "drei Schnitte offen", text: "verfallen: drei Schnitte offen, in expired.md"}]
      | .expired = ($x | length)' "$1"
}

# The balance of a cut for its report: what its list held at its start, how each box stands now, the own sentences that
# expired at it (expired), the maintainer's sentences that turned old at it (oldHuman, one purple card each), and what
# its restore wrote into the list (check, restoreBytes, oldestOpenAt, ownOpen, openOld, oldestOldAt and the receipt:
# handedBytes, handedSha256, read, captured).
cutlist_balance() { # view -> JSON on stdout
  local side; side="$(ticks_side "$1")"
  jq -c "$ticks_state_jq"' . as $l | with_state | . as $s
    | def how($b): ([$l.journal[] | select(.box == $b.id)] | last | .how) // null;
      ([.boxes[] | select(.state == "x" and how(.) != "released")] | length) as $done
    | ([.boxes[] | select(.state == "x" and how(.) == "released")]) as $rel
    | {openBefore: (.openBefore // (.boxes | length)), done: $done, released: ($rel | length),
       forwarded: ([.boxes[] | select(.state != "x")] | length), open: ([.boxes[] | select(.state == "open")] | length),
       repaired: (.repaired // 0), ownUnexamined: (.ownUnexamined // 0), byTool: (.byTool // 0), expired: (.expired // 0),
       releasedHuman: [$rel[] | select(.kind == "human" or .kind == "open-question") | . as $b
         | ([$l.journal[] | select(.box == $b.id)] | last) as $e
         | {key, sentence: ((.core // .title) | .[0:400]), answer: ((.answer // "") | .[0:400]), reason: (($e.reason // "") | .[0:400])}]}
    + (if $l | has("keys") then {keys: $l.keys} else {} end)
    + (if ($l.oldHuman // []) != [] then {oldHuman: $l.oldHuman} else {} end)
    # The self-check of a restore (lib/restore.sh) stands in its list; a save adds its own to the line.
    + ($l | with_entries(select(.key | IN("check", "restoreBytes", "oldestOpenAt", "ownOpen", "openOld", "oldestOldAt",
        "handedBytes", "handedSha256", "read", "captured"))))' "$side"
}

# The guard at the turn end, for a list of the session that holds: a hold without a new journal entry since the
# last one counts on; at the third the tool sets every open box to "[u]" and the turn ends (decision 8702).
# Exit 0 released, 1 counted, 2 not counted (list locked, unreadable or not replaced: the hold stands as it is).
cutlist_hold() { # view
  local side; side="$(ticks_side "$1")"
  TICKS_LOCK_WAIT=2 ticks_lock "$side" 2>/dev/null || return 2
  local q; q="$(ticks_journal_max "$side")"
  jq --arg now "$(ticks_now)" "$ticks_state_jq"' (.journal | map(.seq) | max // 0) as $seq
    | .holds = (if $seq == (.holdSeq // -1) then (.holds // 0) + 1 else 1 end) | .holdSeq = $seq
    | if .holds >= 3 then
        . as $l | ($l | with_state | [.boxes[] | select(.state == "open") | .id]) as $ids
        | .journal += [$ids | to_entries[] | {seq: ($seq + .key + 1), box: .value, how: "unchecked", by: "tool", at: $now,
            reason: "weitergereicht vom Werkzeug nach 3 Halten", text: "ungeprueft: weitergereicht vom Werkzeug nach 3 Halten"}]
        | .byTool = ((.byTool // 0) + ($ids | length)) | .holds = 0 | .holdSeq = (.journal | map(.seq) | max // 0) | .released = true
      else del(.released) end' "$side" > "$side.hold" 2>/dev/null || { rm -f "$side.hold"; ticks_unlock; return 2; }
  local r; r="$(jq -r '.released // false' "$side.hold" | tr -d '\r')"
  if ! jq 'del(.released)' "$side.hold" | ticks_write "$side"; then rm -f "$side.hold"; ticks_unlock; return 2; fi
  rm -f "$side.hold"; ticks_unlock; ticks_register "$1"
  # A release sets boxes to "[u]": each goes to the event log; one not appended is said, the release stands.
  [ "$r" != true ] || ticks_events_after "$side" "${q:-0}" || true
  [ "$r" = true ] && return 0 || return 1
}

# The file the session reads: the view of the cut as written, with the line that names the list to close in.
cutlist_read_file() { # view, read file
  { head -n 1 "$1"; printf '\nList of this cut: %s - close its boxes there; this file is not updated.\n' "$1"
    tail -n +2 "$1"; } > "$2.tmp" && mv -f "$2.tmp" "$2"
}
# The list a read file names, nothing where it names none.
cutlist_of() { # read file
  local l; l="$(grep -m 1 '^List of this cut: ' "$1" 2>/dev/null | tr -d '\r')" || return 0
  l="${l#List of this cut: }"; printf '%s' "${l%% - close its boxes there*}"
}

# The boxes the lists before a cut carry on (open or "[u]"), one candidate per key for the match against the carriers
# of the cut (state_match_held): {key, art, text, ids}, one per line; ids are its short id and its delivery number.
cutlist_carried() { # side lists before the cut ('' ones are skipped)
  local o olds=()
  for o in "$@"; do [ -n "$o" ] && [ -s "$o" ] && olds+=("$o"); done
  [ ${#olds[@]} -gt 0 ] || return 0
  # A changed carrier, a missing instruction and an incomplete restore are no sentence a carrier holds; their key
  # returns with a fresh box.
  jq -nc "$ticks_state_jq"' [inputs | with_state | .boxes[]
      | select(.state != "x" and .kind != "changed" and .kind != "instruction" and .kind != "restore-incomplete")]
    | unique_by(.key)[]
    | {key, art: (.kind // "carried"), text: (.core // .title), ids: [(.key | sid), (.dlv // empty)]}' "${olds[@]}" | tr -d '\r'
}
