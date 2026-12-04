#!/usr/bin/env bash
# The parsers of pb-hook give what the scripts they port give (ww3d/playbook#734): parity-parsers.sh [section ...]
# Run it through `parity.sh parsers`. The named sections (default: those that exercise the parsers) run once,
# and the corpus is every command line they hand to a hook or to one of the awk programs, the forms of
# param-forms.txt and the lines of parsers-extra.txt. Each text then goes to both sides: `segments` in both
# modes, `bg-run` and the parts of lib/heredoc.sh and lib/heredoc-kill.sh. The scripts read it under the C
# locale, as pb-hook does.
# One difference is allowed, in field 7 of a segments record: the order of its distinct values, and with it the
# separator an empty one leaves (see
# src/pb-hook/src/shell/segments/mod.rs). PARITY_PART=<i>/<n> compares only that slice of the corpus;
# PARITY_CORPUS=<folder> keeps the corpus there and reuses it, so the slices record it once.
# shellcheck source=SCRIPTDIR/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

case "${OSTYPE:-}" in
  msys* | cygwin*) program="${PB_HOOK_BIN:-$hooks/bin/win-x64/pb-hook.exe}" ;;
  *) program="${PB_HOOK_BIN:-$hooks/bin/linux-x64/pb-hook}" ;;
esac
# As a path without drive colon: that would split PATH.
par="${PARITY_CORPUS:-$fix/parsers}"; if command -v cygpath > /dev/null; then par="$(cygpath -u "$par")"; fi
mirror="$par/mirror"; corpus="$par/corpus"; seen="$par/seen"; shim="$par/shim"; runs="$fix/parsers-runs"
REAL_AWK="$(command -v awk)"
record_corpus() { # [section ...] -> the distinct texts, listed in $par/distinct
  mkdir -p "$mirror" "$corpus" "$seen" "$shim"
  cp -R "$hooks"/*.sh "$hooks/lib" "$mirror/"
  mkdir -p "$mirror/tests" && cp "$here/param-forms.txt" "$mirror/tests/"
  export REAL_AWK SEEN="$seen"
  # Stands before awk in PATH and keeps what the two programs read.
  cat > "$shim/awk" <<'SHIM'
#!/usr/bin/env bash
for a in "$@"; do
  case "$a" in
    *segments.awk | *bg-run.awk)
      if f="$(mktemp "$SEEN/a-XXXXXXXX")"; then cat > "$f"; exec "$REAL_AWK" "$@" < "$f"; fi ;;
  esac
done
exec "$REAL_AWK" "$@"
SHIM
  # Stands in for a hook: keeps its input and answers nothing, so the sections run fast.
  for g in guard-kill.sh require-rule-read.sh; do
    cat > "$mirror/$g" <<'RECORD'
#!/usr/bin/env bash
if [ ! -t 0 ] && f="$(mktemp "$SEEN/h-XXXXXXXX")"; then cat > "$f"; fi
RECORD
  done
  chmod +x "$shim/awk"
  fixtures="${HOOK_TESTS_FIX:-}"
  if [ -z "$fixtures" ]; then
    fixtures="$par/fixtures"; mkdir -p "$fixtures"
    bash "$here/mkfixtures.sh" "$fixtures" >/dev/null || { echo "mkfixtures.sh failed" >&2; exit 2; }
  fi

  echo "== parser parity: the command lines of the hook sections =="
  sections=("$@")
  if [ ${#sections[@]} -eq 0 ]; then
    sections=(segments guard-kill-background-run guard-kill-commands)
    for f in "$here"/cases/require-rule-read-review-post*.sh; do f="${f##*/}"; sections+=("${f%.sh}"); done
  fi
  for s in "${sections[@]}"; do
    mkdir -p "$par/own/$s" "$seen/$s"
    # The section's own verdicts are its own run's business: here only its texts count.
    SEEN="$seen/$s" PATH="$shim:$PATH" HOOK_TESTS_HOOKS="$mirror" HOOK_TESTS_FIX="$fixtures" \
      HOOK_TESTS_OWN="$par/own/$s" bash "$here/cases/$s.sh" > "$par/$s.log" 2>&1 &
  done
  wait
  # jq on Windows writes CRLF unless told otherwise.
  binary=(); if jq -b -n 1 > /dev/null 2>&1; then binary=(-b); fi
  n=0; commands=0
  for s in "${sections[@]}"; do
    files=("$seen/$s"/*)
    [ -f "${files[0]}" ] || files=()
    if [ ${#files[@]} -gt 0 ]; then ok "$s: texts recorded" "${#files[@]}"; else bad "$s: texts recorded" 0 'at least one'; fi
    for f in "${files[@]}"; do
      n=$((n + 1))
      case "${f##*/}" in
        h-*)
          # A section also hands over text that is no JSON: it holds no command.
          jq "${binary[@]}" -j '.tool_input.command // empty' < "$f" > "$corpus/$n" 2>/dev/null
          [ ! -s "$corpus/$n" ] || commands=$((commands + 1)) ;;
        *) cp "$f" "$corpus/$n" ;;
      esac
    done
  done
  if [ "$commands" -gt 0 ]; then ok "hook inputs with a command" "$commands"; else bad "hook inputs with a command" 0 "at least one"; fi
  n=$((n + 1)); : > "$corpus/$n" # the empty text
  post='gh api repos/o/r/pulls/5/reviews -f event=APPROVE'
  while IFS=$'\t' read -r mode form; do
    case "$mode" in bash | ps) ;; *) continue ;; esac
    n=$((n + 1)); printf '%s' "$form" > "$corpus/$n"
    n=$((n + 1)); printf '%s' "$form; $post" > "$corpus/$n"
  done < "$here/param-forms.txt"
  while IFS= read -r line; do
    case "$line" in '' | '#'*) continue ;; esac
    n=$((n + 1)); printf '%b' "$line" > "$corpus/$n"
  done < "$here/parsers-extra.txt"
  # shellcheck disable=SC2016 # the awk program expands nothing
  find "$corpus" -type f -exec sha256sum {} + | LC_ALL=C sort | "$REAL_AWK" '!seen[$1]++ { sub(/^[*]/, "", $2); print $2 }' > "$par/distinct"
}
[ -f "$par/distinct" ] || record_corpus "$@"

# Field 7 of every record with its values sorted: the one allowed difference.
# shellcheck disable=SC2016 # the awk program expands nothing
sorted_values() { # file
  LC_ALL=C "$REAL_AWK" -F '\037' -v OFS='\037' '{
    if (index($7, "\035")) {
      k = split($7, v, "\035")
      m = 0 # an empty value leaves a separator in one order only, and the gate reads none from it
      for (i = 1; i <= k; i++) if (v[i] != "") { x = v[i]; for (j = m++; j > 0 && v[j] > x; j--) v[j + 1] = v[j]; v[j + 1] = x }
      k = m
      $7 = v[1]; for (i = 2; i <= k; i++) $7 = $7 "\035" v[i]
    }
    print }' "$1"
}
same() { # bash output, pb-hook output -> 0 when both hold the same bytes
  local a="" b=""
  # Builtins only: the outputs hold no NUL, and every spawn counts on Windows.
  IFS= read -r -d '' a < "$1"; IFS= read -r -d '' b < "$2"
  [[ $a == "$b" ]]
}
parts=(subst_only listed_re only_listed keep_substs ops_text strip_heredocs strip_kill_heredocs strip_herestrings)
script_side() { # text file, folder -> one file per part of lib/heredoc.sh
  (
    export LC_ALL=C
    # shellcheck source=SCRIPTDIR/../lib/heredoc.sh
    # shellcheck source=SCRIPTDIR/../lib/heredoc-kill.sh
    . "$hooks/lib/heredoc-kill.sh"
    text=""; IFS= read -r -d '' text < "$1"
    subst_only "$text"; printf '%s' "$sub_out" > "$2/subst_only"
    if [[ $text =~ $listed_re ]]; then echo 0; else echo 1; fi > "$2/listed_re"
    if only_listed "$text"; then echo 0; else echo 1; fi > "$2/only_listed"
    keep_substs "$text"; printf '%s' "$ks_out" > "$2/keep_substs"
    ops_text "$text"; printf '%s' "$ops_out" > "$2/ops_text"
    strip_heredocs "$text"; printf '%s' "$hd_out" > "$2/strip_heredocs"
    strip_kill_heredocs "$text"; printf '%s' "$hd_out" > "$2/strip_kill_heredocs"
    strip_herestrings "$text"; printf '%s' "$hd_out" > "$2/strip_herestrings"
  )
}
compare() { # text file, work folder, binary -> one line per difference
  local file="$1" work="$2" bin="$3" ps flag p status
  for ps in "" 1; do
    flag=(); [ -z "$ps" ] || flag=(--ps)
    SEG_PS="$ps" LC_ALL=C "$REAL_AWK" -f "$hooks/lib/segments.awk" < "$file" > "$work/a"
    "$bin" segments "${flag[@]}" < "$file" > "$work/b"
    if ! same "$work/a" "$work/b"; then
      sorted_values "$work/a" > "$work/as"; sorted_values "$work/b" > "$work/bs"
      same "$work/as" "$work/bs" || echo "segments ${flag[*]}: $file"
    fi
  done
  LC_ALL=C "$REAL_AWK" -f "$hooks/lib/bg-run.awk" < "$file" > "$work/a"
  "$bin" bg-run < "$file" > "$work/b"
  same "$work/a" "$work/b" || echo "bg-run: $file"
  script_side "$file" "$work"
  for p in "${parts[@]}"; do
    "$bin" heredoc "$p" < "$file" > "$work/b"; status=$?
    case "$p" in listed_re | only_listed) echo "$status" > "$work/b" ;; esac
    same "$work/$p" "$work/b" || echo "heredoc $p: $file"
  done
}

echo "== parser parity: the same output =="
mapfile -t texts < "$par/distinct"
workers="${PARITY_JOBS:-$(nproc 2>/dev/null || echo 4)}"
slice="${PARITY_PART:-1/1}"; part_i="${slice%/*}"; part_n="${slice#*/}"
rm -rf "$runs"; mkdir -p "$runs"
for ((w = 0; w < workers; w++)); do
  (
    mkdir -p "$runs/$w"
    for ((i = w; i < ${#texts[@]}; i += workers)); do
      (((i / workers) % part_n == part_i - 1)) || continue
      compare "${texts[i]}" "$runs/$w" "$program" >> "$runs/diff-$w"
      echo x >> "$runs/done-$w"
    done
  ) &
done
wait
due=0
for ((i = 0; i < ${#texts[@]}; i++)); do if (((i / workers) % part_n == part_i - 1)); then due=$((due + 1)); fi; done
expect "every distinct text of the part was compared ($slice of ${#texts[@]})" "$due" "$(cat "$runs"/done-* 2>/dev/null | grep -c x)"
differences="$(cat "$runs"/diff-* 2>/dev/null)"
expect "texts on which pb-hook differs from the scripts" 0 "$(printf '%s' "$differences" | grep -c .)"
if [ -n "$differences" ]; then
  printf '%s\n' "$differences" | head -40
  first="${differences%%$'\n'*}"; first="${first##*: }"
  printf '%s' "--- first differing text: "; od -c "$first" | head -20
  # shellcheck disable=SC2153 # PARITY_REPORT names a file for the whole list
  if [ -n "${PARITY_REPORT:-}" ]; then
    : > "$PARITY_REPORT"
    printf '%s\n' "$differences" | while IFS= read -r d; do printf '%s\n' "$d"; od -c "${d##*: }"; done >> "$PARITY_REPORT"
  fi
fi

# Mutation: a program that says nothing must differ on a command the scripts answer.
printf '#!/usr/bin/env bash\ncat >/dev/null\n' > "$par/silent"; chmod +x "$par/silent"
printf '%s' 'gh api x &' > "$par/mutation"
mkdir -p "$runs/mutation"
got="$(compare "$par/mutation" "$runs/mutation" "$par/silent")"
if [ -n "$got" ]; then ok 'mutation: a silent program differs' differs; else bad 'mutation: a silent program differs' same differs; fi
expect 'the same command through pb-hook agrees' '' "$(compare "$par/mutation" "$runs/mutation" "$program")"

finish
