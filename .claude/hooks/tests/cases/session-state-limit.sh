#!/usr/bin/env bash
# Hook suite section: a save ends inside its limit, with everything it started (ww3d/playbook#750, "Haengende
# Sicherung"): the reader of the pipe in state_match never reads and does not take a TERM, the writer blocks.
# hook-tests: run alone
# Run alone: bash .claude/hooks/tests/cases/session-state-limit.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../session-state-save-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../session-state-save-setup.sh"

echo "== session-state.sh save: it ends in its limit, no child outlives it (ww3d/playbook#750) =="
tx="$fix/sl1.jsonl"; fresh
said 'Ich baue den Hook heute ohne Sperre und melde mich danach.' > "$tx"
# More than a pipe holds, so the writer blocks.
body ww3d_playbook_1 "$(printf '## Open points\n'; for ((i = 0; i < 3000; i++)); do echo "- [ ] carried point $i with a few words more to fill the line"; done)"

# The awk of the match, and only it: notes itself and its writer, ignores TERM and never reads.
stuck="$fix/stuck-bin"; mkdir -p "$stuck"; real_awk="$(command -v awk)"
cat > "$stuck/awk" <<STUB
#!/usr/bin/env bash
case "\$*" in
  *'-v BINMODE=3 -v keys='*)
    [ ! -e "$fix/unmarked" ] || unset PLAYBOOK_STATE_RUN
    trap '' TERM; read -r s < /proc/\$\$/stat; read -r _ _ g _ <<< "\${s##*) }"
    echo "\$g" >> "$fix/stuck.groups"; exec sleep 40 ;;
esac
exec "$real_awk" "\$@"
STUB
chmod +x "$stuck/awk"

run_stuck() { # outer command words... -> global rc, secs, left (processes of the run's group still alive)
  rm -f "$fix/stuck.groups"; local t0=$SECONDS g i
  (cd "$proj" && PATH="$stuck:$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$proj" \
    CLAUDE_CODE_SESSION_ID=sl1 PLAYBOOK_STATE_LIMIT_SEC="$limit" "$@" bash "$ss" save --carrier ww3d/playbook#1 \
    --transcript "$tx" > "$fix/stuck.out" 2>&1); rc=$?
  secs=$((SECONDS - t0)); left=0
  # A KILL takes effect a moment after it was sent: up to 5 s for it, far short of the stub's 40.
  local n
  while read -r g; do
    for ((i = 0; i < 50; i++)); do n="$(running_in "$g")"; [ "$n" -ne 0 ] || break; sleep 0.1; done
    left=$((left + n))
  done < "$fix/stuck.groups"
}
# The whole group, not the stub alone: the writer and the shells above it too. A zombie has ended and only waits to be
# collected, which an orphan's new parent may leave out.
running_in() { # process group -> count
  local f s st g n=0
  for f in /proc/[0-9]*/stat; do
    { read -r s < "$f"; } 2>/dev/null || continue
    read -r st _ g _ <<< "${s##*) }"
    if [ "$g" = "$1" ] && [ "$st" != Z ]; then n=$((n + 1)); fi
  done
  echo "$n"
}
ended() { # case, longest seconds
  expect "$1: the match was reached" 1 "$(wc -l < "$fix/stuck.groups" 2>/dev/null | tr -d ' ')"
  if [ "$rc" -eq 124 ] || [ "$rc" -eq 137 ]; then ok "$1: ends as over its time" "$rc"; else bad "$1: ends as over its time" "$rc" "124 or 137"; fi
  if [ "$secs" -le "$2" ]; then ok "$1: inside its limit" "$secs s"; else bad "$1: inside its limit" "$secs s" "at most $2 s"; fi
  expect "$1: no child is left" 0 "$left"
  absent_file "$1: no cursor is written" "$proj/.agent/state/sl1.json"
}

limit=8; run_stuck; ended 'own limit' 25
# The call as found on 2026-12-03: a `timeout` of the caller that sends TERM only.
limit=90; run_stuck timeout 8; ended 'caller timeout without -k' 25
# A KILL of the caller reaches its own process group only, and the run has another.
limit=90; run_stuck timeout -s KILL 8; ended 'caller KILL' 25

# What of the run's group carries no mark ends with the group.
: > "$fix/unmarked"; limit=8; run_stuck; ended 'a child without the mark' 25; rm -f "$fix/unmarked"

# A shell that takes the TERM and goes on ends at the KILL after it. BASH_ENV sets the trap in the run's shell alone.
# shellcheck disable=SC2016 # the text of a script or a pattern, expanded where it runs
printf '[ -z "${PLAYBOOK_STATE_BOUND:-}" ] || trap : TERM\n' > "$fix/goes-on.sh"
export BASH_ENV="$fix/goes-on.sh"
limit=8; run_stuck; ended 'a shell that goes on after TERM' 25
unset BASH_ENV

# A `timeout` around a shell sends KILL too (-k): a TERM that is lost would otherwise be waited on for good.
# shellcheck disable=SC2016 # the text of a script or a pattern, expanded where it runs
pat='(^|[^-_a-zA-Z])timeout( +-v)? +["$0-9]([^|;]*(bash|[$]BASH)|[^ ]* +\\$)'
expect 'hooks: every timeout around a shell has -k' '' "$(grep -rnE "$pat" "$hooks" --include='*.sh' --exclude-dir=tests)"

# The KILL after the TERM gives 137: whoever reads the status of a `timeout` takes it like its 124, within three
# statements of the call. A status that the call's own statement throws away or reads as yes or no (if) names no code.
unmapped() { # files -> "file:line" of each call without a 137
  awk '
    function flush(   i, j, ok) {
      for (i = 1; i <= n; i++) {
        s = st[i]; gsub(/=\(timeout/, "=(", s)
        if (s !~ /(^|[^-_a-zA-Z])timeout( +-v)?( +-k +[^ ]+)? +["$0-9]/ || s ~ /&[ \t]*$/ || s ~ /[|][|] +(true|return 1|rm -f|[a-z_]+=("|1))/ || s ~ /; then[ 	]*$/) continue
        ok = 0
        for (j = i; j <= i + 3 && j <= n; j++) if (st[j] ~ /(^|[^0-9])137([^0-9]|$)/) ok = 1
        if (!ok) print file ":" at[i]
      }
      n = 0; open = 0
    }
    FNR == 1 { flush(); file = FILENAME }
    /^[ \t]*#/ { next }
    { if (open) st[n] = st[n] " " $0; else { st[++n] = $0; at[n] = FNR }; open = /\\$/ }
    END { flush() }
  ' "$@"
}
mapfile -t hook_files < <(find "$hooks" -name '*.sh' -not -path '*/tests/*')
expect 'hooks: every status of a timeout takes 137 like 124' '' "$(unmapped "${hook_files[@]}")"

# A `timeout` inside the save has a process group of its own, which the deadline of the save does not reach by its
# group: the channel command's shell takes the TERM, the child under it does not.
cat > "$fix/deaf.sh" <<DEAF
bash -c 'trap "" TERM; read -r s < /proc/\$\$/stat; read -r _ _ g _ <<< "\${s##*) }"; echo "\$g" >> "$fix/stuck.groups"; exec sleep 40'
true
DEAF
export PLAYBOOK_CARRIER_TEXT_CMD="bash $fix/deaf.sh"
limit=8; run_stuck; ended 'inner timeout, own limit' 25
limit=90; run_stuck timeout -s KILL 8; ended 'inner timeout, caller KILL' 25

# A save that ends in time takes with it what a step of it left behind.
cat > "$fix/left.sh" <<LEFT
bash -c 'read -r s < /proc/\$\$/stat; read -r _ _ g _ <<< "\${s##*) }"; echo "\$g" >> "$fix/stuck.groups"; exec sleep 40' > /dev/null 2>&1 &
sleep 1
# Out of the session: meant to stay.
perl -MPOSIX -e 'setsid() or die; open my \$f, ">", \$ARGV[0] or die; print \$f \$\$; close \$f; exec "sleep", "120"' "$fix/gone.pid" > /dev/null 2>&1 &
sleep 1
LEFT
# Another run's process in the same session.
PLAYBOOK_STATE_RUN=other sleep 120 > /dev/null 2>&1 &
other=$!
export PLAYBOOK_CARRIER_TEXT_CMD="bash $fix/left.sh"
body ww3d_playbook_1 '## Open points'
limit=90; run_stuck
expect 'left behind: the save itself ran in its time' 0 "$rc"
expect 'left behind: a child was left' yes "$([ -s "$fix/stuck.groups" ] && echo yes || echo no)"
expect 'left behind: no child is left' 0 "$left"
gone="$(cat "$fix/gone.pid" 2>/dev/null)"
expect 'left behind: what left the session stays' yes "$([ -n "$gone" ] && kill -0 "$gone" 2>/dev/null && echo yes || echo no)"
expect 'left behind: another run keeps its process' yes "$(kill -0 "$other" 2>/dev/null && echo yes || echo no)"
kill "$other" ${gone:+"$gone"} 2>/dev/null
unset PLAYBOOK_CARRIER_TEXT_CMD
finish
