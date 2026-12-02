# shellcheck shell=bash
# shellcheck disable=SC2154 # cutlist_num and cutfold_upto are set by lib/cutlist.sh and lib/cutfold.sh
# Sourced by lib/ticks.sh, never run: the cold lists of a session packed, and temp leftovers swept
# (ww3d/playbook#767, decision 3). Only a save calls it, never a restore. A packed list is read with
# tar -xJf archive-<from>-<to>.tar.xz cut-<n>.json; packed.txt beside the archives names the lists packed there.

# Lists of one save, as <folder>/archive-<from>-<to>.tar.xz: written to a temp file, tested, its content held against
# the names, renamed, and only then the lists removed. A run that ends anywhere leaves every list on disk or in a
# tested archive. Exit 2 where nothing was removed.
cutpack_archive() { # folder, file names in it...
  local d="$1" first last name tmp want have f; shift
  cutlist_num "/$1" || return 2; first="$((10#$cutlist_num))"
  cutlist_num "/${*: -1}" || return 2; last="$((10#$cutlist_num))"
  name="$d/archive-$first-$last.tar.xz"
  want="$(printf '%s\n' "$@" | LC_ALL=C sort)"
  # An archive of that name holding them all already: a run that ended before the removal.
  if [ ! -e "$name" ]; then
    tmp="$name.$$.tmp"
    if ! { (cd "$d" && XZ_OPT=-6 tar -cJf "${tmp##*/}" -- "$@") && xz -t "$tmp" \
      && [ "$(tar --force-local -tJf "$tmp" | tr -d '\r' | LC_ALL=C sort)" = "$want" ]; }; then
      rm -f "$tmp"; echo "not packed: $name" >&2; return 2
    fi
    ticks_replace "$tmp" "$name" || return 2
  else
    have=$'\n'"$(tar --force-local -tJf "$name" | tr -d '\r')"$'\n'
    for f in "$@"; do
      [[ $have == *$'\n'"$f"$'\n'* ]] || { echo "not packed: $name stands with other content" >&2; return 2; }
    done
  fi
  printf '%s\n' "$@" | sed -n 's/^cut-\([0-9]*\)\.json$/\1/p' >> "$d/packed.txt" || return 2
  (cd "$d" && rm -f -- "$@")
}

# One full batch (TICKS_PACK_BATCH lists, default 4: the biggest lists pack in under 5 s) of the lists the fold
# state holds already; the oldest first, one batch a save. A fold state that does not fit the disk packs nothing.
cutpack_cold() { # session
  local d f n batch="${TICKS_PACK_BATCH:-4}" files=() k=0; d="$(cutlist_dir "$1")"
  [[ $batch =~ ^[1-9][0-9]*$ ]] || batch=4
  cutfold_check "$1"; [ "$cutfold_upto" -gt 0 ] || return 0
  while IFS= read -r f; do
    { [ -n "$f" ] && cutlist_num "$f"; } || continue
    n=$((10#$cutlist_num)); [ "$n" -le "$cutfold_upto" ] || break
    files+=("cut-$n.json"); [ ! -f "$d/cut-$n.md" ] || files+=("cut-$n.md")
    k=$((k + 1)); [ "$k" -lt "$batch" ] || break
  done <<< "$(ticks_session_lists "$1")"
  [ "$k" -ge "$batch" ] || return 0
  cutpack_archive "$d" "${files[@]}"
}

# Whether a running process holds a lock in the folder.
cutpack_locked() { # folder
  local p pid
  for p in "$1"/*.lock/pid; do
    [ -r "$p" ] || continue
    pid=""; IFS= read -r pid 2>/dev/null < "$p" || true # builtin: a session holds many dead locks
    pid="${pid%$'\r'}"
    [ -z "$pid" ] || ! kill -0 "$pid" 2>/dev/null || return 0
  done
  return 1
}

# The folder of a predecessor session in this clone, packed like cutpack_cold with no batch: the lists the fold state
# holds (cut <= upTo), their views and their registry entries go; a newer list stays for the fold to read.
cutpack_whole() { # session
  local d f n files=() names=() reg v left=0; d="$(cutlist_dir "$1")"
  [ -d "$d" ] && ! cutpack_locked "$d" || return 0
  cutfold_check "$1"
  while IFS= read -r f; do
    { [ -n "$f" ] && cutlist_num "$f"; } || continue
    n=$((10#$cutlist_num))
    [ "$n" -le "$cutfold_upto" ] || { left=1; continue; }
    files+=("cut-$n.json"); names+=("cut-$n.md"); [ ! -f "$d/cut-$n.md" ] || files+=("cut-$n.md")
  done <<< "$(ticks_session_lists "$1")"
  [ ${#files[@]} -gt 0 ] || return 0
  cutpack_archive "$d" "${files[@]}" || return 2
  [ "$left" -eq 1 ] || rm -f "$d/carriers.txt" "$d/carriers.txt.gz"
  reg="$(ticks_registry)"
  for f in "$reg"/*; do
    [ -f "$f" ] || continue
    v="$(head -n 1 "$f" | tr -d '\r')"; [[ $v == */ticks/"$1"/cut-*.md ]] || continue
    for n in "${names[@]}"; do [ "${v##*/}" != "$n" ] || { rm -f "$f"; break; }; done
  done
}

# The predecessors the restore of a session noted (a folder of this clone), packed up to their fold state.
cutpack_predecessors() { # session
  local f p; f="$(cutlist_dir "$1")/predecessors"
  [ -r "$f" ] || return 0
  while IFS= read -r p || [ -n "$p" ]; do
    p="${p%$'\r'}"
    { [[ $p =~ ^[A-Za-z0-9_-]+$ ]] && [ "$p" != "$1" ] && [ "$p" != open ]; } || continue
    cutpack_whole "$p" || return 2
  done < "$f"
}

# Temp leftovers of writes that ended early, older than TICKS_SWEEP_MINUTES (10), removed where no process holds a lock
# in the folder; their number on stdout.
cutpack_sweep() { # session
  local d n=0; d="$(cutlist_dir "$1")"
  if [ -d "$d" ] && ! cutpack_locked "$d"; then
    n="$(find "$d" -maxdepth 1 -type f \( -name 'cut-*.json.??????' -o -name 'fold.json.??????' \
      -o -name 'closed.keys.??????' -o -name '*.tmp' \) -mmin "+${TICKS_SWEEP_MINUTES:-10}" -print -delete | wc -l)"
    n=$((n))
  fi
  echo "$n"
}

# The packing of a save: leftovers first, then a batch of cold lists, then the predecessors. {swept} on stdout; a
# packing that fails is said and leaves its lists on disk, the save goes on.
cutpack_save() { # session
  local n; n="$(cutpack_sweep "$1")" || n=0
  if command -v xz >/dev/null 2>&1; then
    cutpack_cold "$1" || true
    cutpack_predecessors "$1" || true
  else echo "not packed: xz is missing" >&2; fi
  printf '{"swept":%s}' "${n:-0}"
}
