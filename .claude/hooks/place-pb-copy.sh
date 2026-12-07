#!/usr/bin/env bash
#
# Places pb beside the checked-in programs (ww3d/playbook#734, decision 29). Generic, byte-identical across
# consumers. Says nothing and never blocks.
#   Stop hook (no argument): places a missing copy, so a session that started without it is healed at the turn's end.
#   SessionStart entry (`start`, step 6a): the only bash part of the start. It places this platform's program before
#     the first start of the program, which no program can do for itself, replaces a copy that differs, and becomes
#     `pb hook start`, which holds everything read-confirm.sh did. A copy that did not come to be: the checked-in
#     program answers, and its receipt names the lack; with no program at all, one line says so.

# shellcheck source=SCRIPTDIR/lib/pb-copy.sh
if . "${BASH_SOURCE[0]%/*}/lib/pb-copy.sh" 2>/dev/null; then
  if [ "${1:-}" = start ]; then
    pb_dir="${CLAUDE_PROJECT_DIR:-$PWD}/.claude/hooks/bin"
    if [ -d "$pb_dir" ]; then
      pb_copy_paths "$pb_dir"
      # shellcheck disable=SC2154 # pb_source and pb_copy are set by pb_copy_paths in lib/pb-copy.sh
      if [ -f "$pb_source" ] && ! cmp -s "$pb_source" "$pb_copy" 2>/dev/null; then
        pb_copy_write
        # a copy that stays old (a locked file) would not know `start`: the checked-in program answers
        cmp -s "$pb_source" "$pb_copy" 2>/dev/null || exec "$pb_source" hook start
      fi
      if [ -f "$pb_copy" ]; then exec "$pb_copy" hook start; fi
      if [ -f "$pb_source" ]; then exec "$pb_source" hook start; fi
    fi
    printf '%s\n' '{"systemMessage":"pb fehlt — Reparatur: git checkout -- .claude/hooks/bin, dann die Session neu starten"}'
  else
    pb_copy_if_missing || true
  fi
fi
exit 0
