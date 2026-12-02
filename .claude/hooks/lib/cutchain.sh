# shellcheck shell=bash
# shellcheck disable=SC2154 # ticks_state_jq comes from lib/ticks.sh, which sources this file
# Sourced by lib/ticks.sh, never run: the chain over the closed keys (ww3d/playbook#767, decision log
# docs/decisions/2026-12-01T1403Z-playbook-767-bounded-lists-decisions.md, highlight F1). Every cut seals its list
# with the closed keys: how many, the sha256 of the sorted set, how many are new, and a chain over the link before.
# The set itself stands in ticks/<session>/closed.keys, one key a line; the line in cuts.jsonl is its witness. A cut
# proves that no key of the set before it left it, a box the check reopened aside. Plus the bytes of a session.

# The closed keys of a side list, sorted by their bytes, one a line.
cutchain_keys() { # side list
  jq -r "$ticks_state_jq"' with_state | [(.closedKeys // [])[], (.boxes[] | select(.state == "x") | .key)]
    | .[] | ckey | tostring | gsub("\r"; "") | gsub("\n"; " ")' < "$1" | tr -d '\r' | LC_ALL=C sort -u
}
cutchain_sha() { local h; h="$(sha256sum < "$1")" && printf '%s' "${h%% *}"; } # file

# The link of list <n> of a session as JSON, nothing without one: the line in cuts.jsonl where one carries it, else the
# seal in the list itself.
cutchain_link() { # session, side list of that cut
  local cuts l=""; cuts="$(ticks_project)/.agent/state/cuts.jsonl"; cutlist_num "$2" || return 0
  if [ -r "$cuts" ]; then
    l="$(grep -F "\"session\":\"$1\"" "$cuts" | grep -F "\"closed\":{\"list\":$((10#$cutlist_num))," | tail -n 1)"
    [ -z "$l" ] || l="$(printf '%s' "$l" | jq -c .closed | tr -d '\r')"
  fi
  [ -n "$l" ] || l="$(jq -c '.sealed // empty' < "$2" | tr -d '\r')"
  printf '%s' "$l"
}

# Seals the new list: <work>/seal.json (the link of this cut), <work>/seal.break (why the proof fails, empty else) and
# <work>/closed.keys. The set before comes from the folder of the list before, for a revived session from the old one
# with its keys renamed.
cutchain_seal() { # session, new list (JSON file), list number, work folder, side list before ('' none) [, renamed from]
  local s="$1" d="$4" prev="$5" old="${6:-}" ps link="" sha n new=0 chain="" before="" why="" re=0
  cutchain_keys "$2" > "$d/closed.keys" || return 2
  : > "$d/seal.before"
  if [ -n "$prev" ]; then
    ps="${old:-$s}"; link="$(cutchain_link "$ps" "$prev")" || return 2
  fi
  if [ -n "$link" ]; then
    IFS=' ' read -r before chain <<< "$(printf '%s' "$link" | jq -r '"\(.sha256) \(.chain)"' | tr -d '\r')"
    if [ -r "${prev%/*}/closed.keys" ]; then tr -d '\r' < "${prev%/*}/closed.keys" > "$d/seal.before" || return 2; fi
    [ "$(cutchain_sha "$d/seal.before")" = "$before" ] \
      || why="closed chain: closed.keys does not hash to the link of ${prev##*/}"
    if [ -n "$old" ]; then
      awk -v o="$old:" -v n="$s:" 'index($0, o) == 1 { $0 = n substr($0, length(o) + 1) } { print }' "$d/seal.before" \
        | LC_ALL=C sort -u > "$d/seal.renamed" && mv -f "$d/seal.renamed" "$d/seal.before" || return 2
    fi
    LC_ALL=C comm -23 "$d/seal.before" "$d/closed.keys" > "$d/seal.missing" || return 2
    if [ -s "$d/seal.missing" ]; then
      # A box the check opened again left the set with its reason in the journal of the list before.
      jq -r "$ticks_state_jq"' with_state | ([.journal[] | select(.how == "reopened" or .how == "uncheckable") | .box]) as $r
        | .boxes[] | select(.state != "x" and (.id as $i | $r | index($i)) != null) | .key | ckey | tostring' < "$prev" \
        | tr -d '\r' | LC_ALL=C sort -u > "$d/seal.reopened" || return 2
      re="$(LC_ALL=C comm -12 "$d/seal.missing" "$d/seal.reopened" | wc -l)"
      LC_ALL=C comm -23 "$d/seal.missing" "$d/seal.reopened" > "$d/seal.lost" || return 2
      [ ! -s "$d/seal.lost" ] || why="closed chain: $(wc -l < "$d/seal.lost") closed keys of ${prev##*/} are closed no longer, the first: $(head -n 1 "$d/seal.lost")"
    fi
  fi
  new="$(LC_ALL=C comm -13 "$d/seal.before" "$d/closed.keys" | wc -l)"
  n="$(wc -l < "$d/closed.keys")"; sha="$(cutchain_sha "$d/closed.keys")" || return 2
  chain="$(printf '%s %s %s\n' "$chain" "$((n))" "$sha" | sha256sum)"; chain="${chain%% *}"
  jq -nc --argjson l "$3" --argjson n "$((n))" --arg sha "$sha" --argjson new "$((new))" --arg chain "$chain" \
    --argjson re "$((re))" --arg old "$old" '{list: $l, n: $n, sha256: $sha, new: $new, chain: $chain}
      + (if $re > 0 then {reopened: $re} else {} end) + (if $old != "" then {renamed: $old} else {} end)' \
    > "$d/seal.json" || return 2
  printf '%s' "$why" > "$d/seal.break"
}

# The set of the sealed list takes its place beside it, from a temp file in the same folder.
cutchain_commit() { # folder of the list, work folder
  local tmp; tmp="$(mktemp "$1/closed.keys.XXXXXX")" || return 2 # tmp-ok: beside the set, one volume
  cat "$2/closed.keys" > "$tmp" || { rm -f "$tmp"; return 2; }
  ticks_replace "$tmp" "$1/closed.keys"
}

# The bytes of ticks/<session>/ and of the session's read files, and the lists packed there, as JSON.
cutchain_bytes() { # session
  local d state bytes packed=0 f; d="$(cutlist_dir "$1")"; state="$(ticks_project)/.agent/state"
  local files=()
  for f in "$state/$1-restore.md" "$state/$1-restore-all.md" "$state/$1-save.md"; do [ ! -f "$f" ] || files+=("$f"); done
  bytes="$({ find "$d" -type f -printf '%s\n' 2>/dev/null
    [ ${#files[@]} -eq 0 ] || stat -c %s "${files[@]}"; } | awk '{ s += $1 } END { printf "%.0f", s }')"
  # A removal that ran again names its lists twice.
  [ ! -r "$d/packed.txt" ] || packed="$(sort -u "$d/packed.txt" | grep -c .)"
  printf '{"stateBytes":%s,"packedLists":%s}' "${bytes:-0}" "${packed:-0}"
}
