# shellcheck shell=bash
# shellcheck disable=SC2154 # ticks_ledger_def and ticks_jq_fold come from lib/ticks.sh, which sources this file
# Sourced by lib/ticks.sh, never run: the fold state of a session's cold lists (ww3d/playbook#767, decision 1).
# ticks/<session>/fold.json holds the fold over every list up to upTo: led (one raw entry per key, as ledger_add puts
# it), ob (the box of every key that did not end), closed (the union of the closedKeys) and lists (cut, created,
# source, bytes, mtime, sha256 of each folded list). A reader folds only the lists after upTo on top of it. A list is
# cold when it is older than the newest, no read file of the session names it and the register does not hold it; the
# redirect of close and check (cutlist_redirect) never writes an older list, so the state cannot go stale. Every
# reader still compares size and time of the folded lists on disk; on a difference it folds everything anew.

cutfold_file() { printf '%s/fold.json' "$(cutlist_dir "$1")"; } # session

# One step over a packet of lists on the state $start {led, ob, closed, lists}.
# shellcheck disable=SC2016 # jq text, not shell
cutfold_step_jq="$ticks_ledger_def"'
  reduce lists as $x ({led: ($start.led // {}), ck: {}, ob: ($start.ob // {}), closed: ($start.closed // {}),
      lists: ($start.lists // [])}; ($dir + $x.f) as $f
    | $x.l as $l | ($l | with_state) as $s | ledger_add($l; $s; $f) | .ck as $ck
    | .ob += (reduce ($s.boxes[] | select(.state != "x")) as $b ({}; ({ck: $ck} | ck($b.key)) as $k
        | if .[$k] == null then .[$k] = $b else . end))
    | reduce ($l.closedKeys // [])[] as $c (.; .closed[$c] = true)
    | .lists += [{cut: $l.cut, created: $l.created, source: $l.source, file: $x.f}])
  | del(.ck)'
# The state as it is stored: of each entry only what the ledger reads, a box only for a key that did not end.
# shellcheck disable=SC2016 # jq text, not shell
cutfold_store_jq='.led as $led
  | .led |= map_values(if has("raw") then .raw |= ({key, id, kind, state, at, hops, old}
        + (if .core != null then {core} else {title} end)) else . end)
  | .ob |= with_entries(select(($led[.key] | .raw.state // .state) != "x"))
  | ($stat | split("\n") | map(select(length > 0) | split(" ") | {key: .[0], value: {bytes: (.[1] | tonumber),
      mtime: (.[2] | tonumber), sha256: .[3]}}) | from_entries) as $m
  | .lists |= map(if .file != null then (. + ($m[.file] // {})) | del(.file) else . end)
  | .upTo = $upto'

# The highest number up to which every list of the session is cold, into cutfold_bound_n. New: the list being built.
cutfold_bound() { # session, side list of the new cut ('' none)
  local d n f v l block=0 reg newest=0 state; d="$(cutlist_dir "$1")"; state="$(ticks_project)/.agent/state"
  for f in "$d"/cut-*.json; do cutlist_num "$f" && [ "$((10#$cutlist_num))" -gt "$newest" ] && newest=$((10#$cutlist_num)); done
  block="$newest"
  [ -z "${2:-}" ] || ! cutlist_num "$2" || block="$((10#$cutlist_num))"
  reg="$(cat "$(ticks_registry)"/* 2>/dev/null)"
  for f in "$state/$1-restore.md" "$state/$1-restore-all.md" "$state/$1-save.md"; do
    [ -r "$f" ] || continue
    l="$(cutlist_of "$f")"; [ -z "$l" ] || reg="$reg"$'\n'"$l"
  done
  while IFS= read -r v; do
    v="${v%$'\r'}"; { [[ $v == */ticks/"$1"/cut-*.md ]] && cutlist_num "$v"; } || continue
    n=$((10#$cutlist_num)); [ "$n" -ge "$block" ] || block=$n
  done <<< "$reg"
  cutfold_bound_n=$((block > 0 ? block - 1 : 0))
}

# Whether an archive of the folder spans the list number (lib/cutpack.sh).
cutfold_archived() { # folder, n
  local a r
  for a in "$1"/archive-*.tar.xz; do
    [ -e "$a" ] || continue
    r="${a##*/archive-}"; r="${r%.tar.xz}"
    [ "$2" -lt "${r%-*}" ] || [ "$2" -gt "${r#*-}" ] || return 0
  done
  return 1
}

# fold.json against the disk, without reading a list: globals cutfold_upto (0: no usable state) and cutfold_mismatch
# (why a state that stands there is not used, '' else).
cutfold_check() { # session
  local d f heads n bytes mtime now; d="$(cutlist_dir "$1")"; f="$d/fold.json"
  cutfold_upto=0; cutfold_mismatch=""
  [ -e "$f" ] || return 0
  heads="$(jq -r 'if (.led | type) == "object" and (.ob | type) == "object" and (.upTo | type) == "number"
      then .upTo, (.lists[] | "\(.cut) \(.bytes // "-") \(.mtime // "-")") else error("no fold state") end' 2>/dev/null < "$f" \
    | tr -d '\r')" || heads=""
  [ -n "$heads" ] || { cutfold_mismatch="fold.json not readable"; return 0; }
  local -A on=() packed=()
  local a r k
  # The list numbers the packed archives span, from their names: marked once, not searched per list.
  for a in "$d"/archive-*.tar.xz; do
    [ -e "$a" ] || continue
    r="${a##*/archive-}"; r="${r%.tar.xz}"
    for ((k = ${r%-*}; k <= ${r#*-}; k++)); do packed[$k]=1; done
  done
  while read -r n bytes mtime; do [ -z "$n" ] || on["${n#cut-}"]="$bytes $mtime"; done <<< "$(cd "$d" 2>/dev/null \
    && stat -c '%n %s %Y' cut-*.json 2>/dev/null | sed 's/\.json / /')"
  { read -r cutfold_upto
    while read -r n bytes mtime; do
      now="${on[$n]:-}"
      if [ -n "$now" ]; then
        [ "$bytes" = - ] || [ "$now" = "$bytes $mtime" ] || { cutfold_mismatch="cut-$n changed after it was folded"; break; }
      elif [ -z "${packed[$n]:-}" ]; then cutfold_mismatch="cut-$n is gone without an archive"; break; fi
    done
  } <<< "$heads"
  [ -z "$cutfold_mismatch" ] || cutfold_upto=0
}

# The lists of the packed archives into <work>/unpacked, oldest first into the array cutfold_arch: only a full fold
# reads them.
cutfold_unpack() { # session, work folder
  local d a f byn=(); d="$(cutlist_dir "$1")"; cutfold_arch=()
  for a in "$d"/archive-*.tar.xz; do
    [ -e "$a" ] || continue
    { mkdir -p "$2/unpacked" && tar --force-local -xJf "$a" -C "$2/unpacked" --wildcards 'cut-*.json'; } \
      || { echo "cannot read $a" >&2; return 2; }
  done
  for f in "$2"/unpacked/cut-*.json; do
    [ -s "$f" ] && cutlist_num "$f" && [ ! -e "$d/${f##*/}" ] && byn[10#$cutlist_num]="$f"
  done
  [ ${#byn[@]} -eq 0 ] || cutfold_arch=("${byn[@]}")
}

# The fold over the cold lists of the session into <work>/fold.state ('' as a file: nothing before the hot ones), the
# lists after them into the array cutfold_hot. A state to be stored goes to <work>/fold.next for cutfold_commit.
# Global cutfold_seed: the file the fold of the hot lists starts from. Exit 1 where the session has no list but the
# new one, 2 on a read error.
cutfold_prepare() { # session, side list of the new cut ('' none), work folder
  local d f n cold=() st; d="$(cutlist_dir "$1")"
  cutfold_check "$1"; cutfold_bound "$1" "$2"
  cutfold_hot=(); cutfold_arch=(); cutfold_seed="$3/fold.empty"; echo '{}' > "$cutfold_seed" || return 2
  # A copy in the work folder: jq opens no file of a long path (ww3d/playbook#765), and --slurpfile cannot read stdin.
  [ "$cutfold_upto" -eq 0 ] || { cp "$d/fold.json" "$3/fold.seed" && cutfold_seed="$3/fold.seed"; } || return 2
  while IFS= read -r f; do
    { [ -n "$f" ] && [ "$f" != "$2" ] && cutlist_num "$f"; } || continue
    n=$((10#$cutlist_num))
    [ "$n" -gt "$cutfold_upto" ] || continue
    if [ "$n" -le "$cutfold_bound_n" ]; then cold+=("$f"); else cutfold_hot+=("$f"); fi
  done <<< "$(ticks_session_lists "$1")"
  [ "$cutfold_upto" -ne 0 ] || cutfold_unpack "$1" "$3" || return 2
  [ "$cutfold_upto" -ne 0 ] || [ $((${#cold[@]} + ${#cutfold_hot[@]} + ${#cutfold_arch[@]})) -gt 0 ] || return 1
  if [ ${#cutfold_arch[@]} -gt 0 ]; then
    ticks_fold_start="$cutfold_seed" ticks_jq_fold cutfold_arch "$cutfold_step_jq" . -nc > "$3/fold.arch" || return 2
    cutfold_seed="$3/fold.arch"
  fi
  [ $((${#cold[@]} + ${#cutfold_arch[@]})) -gt 0 ] || return 0
  st="$3/fold.state"
  if [ ${#cold[@]} -gt 0 ]; then
    ticks_fold_start="$cutfold_seed" ticks_jq_fold cold "$cutfold_step_jq" . -nc > "$st" || return 2
    # Size, time and checksum of each list folded now, by its name.
    (cd "$d" && stat -c '%n %s %Y' "${cold[@]##*/}" > "$3/fold.size" \
      && sha256sum "${cold[@]##*/}" | command cut -c 1-64 > "$3/fold.sum") \
      && paste -d ' ' "$3/fold.size" "$3/fold.sum" > "$3/fold.stat" || return 2
  else cp "$cutfold_seed" "$st" || return 2; : > "$3/fold.stat"; fi
  cutfold_seed="$st"
  n="$cutfold_upto"
  [ ${#cutfold_arch[@]} -eq 0 ] || { cutlist_num "${cutfold_arch[-1]}"; n=$((10#$cutlist_num)); }
  [ ${#cold[@]} -eq 0 ] || { cutlist_num "${cold[-1]}"; n=$((10#$cutlist_num)); }
  jq -c --rawfile stat "$3/fold.stat" --argjson upto "$n" "$cutfold_store_jq" "$st" > "$3/fold.next" || return 2
}

# The state cutfold_prepare folded takes the place of fold.json, from a temp file in the same folder.
cutfold_commit() { # session, work folder
  [ -s "$2/fold.next" ] || return 0
  local f tmp; f="$(cutfold_file "$1")"
  tmp="$(mktemp "$f.XXXXXX")" || return 2 # tmp-ok: beside fold.json, so the rename stays on one volume
  cat "$2/fold.next" > "$tmp" || { rm -f "$tmp"; return 2; }
  ticks_replace "$tmp" "$f"
}

# The ledger over every list of the session into a file: the fold state and the lists after it.
cutfold_ledger() { # session, out file
  local w rc=0; w="$(hook_mktemp -d cutfold)" || return 2
  cutfold_prepare "$1" "" "$w" || rc=$?
  if [ "$rc" -eq 1 ]; then echo '{}' > "$2"; rm -rf "$w"; return 0; fi
  if [ "$rc" -eq 0 ]; then
    if [ ${#cutfold_hot[@]} -gt 0 ]; then
      ticks_fold_start="$cutfold_seed" ticks_jq_fold cutfold_hot "$cutfold_step_jq" "$ticks_ledger_def ledger_done" -n \
        > "$2" || rc=2
    else jq "$ticks_ledger_def ledger_done" "$cutfold_seed" > "$2" || rc=2; fi
  fi
  [ "$rc" -ne 0 ] || cutfold_commit "$1" "$w" || rc=2
  rm -rf "$w"; return "$rc"
}
