#!/usr/bin/env bash
# Hook suite section: session-state.sh save - the linked issues and the further channel, read errors and the
# conditional fetch (ww3d/playbook#487, ww3d/playbook#701).
# Run alone: bash .claude/hooks/tests/cases/session-state-save-fetch.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../session-state-save-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../session-state-save-setup.sh"

# The haystack: linked issues one level deep, each body fetched once; the further channel.
tx4="$fix/ss4.jsonl"; fresh; { said 'Ich baue zuerst den Abgleich ueber alle verlinkten Issues und dann die Liste.'; said 'Ich schreibe den Kanal-Text heute neu.'; } > "$tx4"
body ww3d_playbook_4 'Siehe #5 und ww3d/other#6 und https://github.com/ww3d/playbook/issues/5'
body ww3d_playbook_5 'Ich baue zuerst den Abgleich ueber alle verlinkten Issues und dann die Liste. Siehe #7.'
body ww3d_other_6 'nichts'
body ww3d_playbook_7 'Ich schreibe den Kanal-Text heute neu.'
: > "$forge/calls.log"
SS_SESSION=ss4 save --carrier ww3d/playbook#4 --carrier ww3d/playbook#4 --transcript "$tx4"
check_not_contains 'haystack: a linked body carries a candidate' 'den Abgleich' "$(SS_SESSION=ss4 list)"
check_contains 'haystack: a link two levels deep is not followed' 'Kanal-Text' "$(SS_SESSION=ss4 list)"
expect 'haystack: each body is fetched once' 3 "$(sort -u "$forge/calls.log" | wc -l | tr -d ' ')"
expect 'haystack: a carrier named twice is fetched once, a link named twice too' 3 "$(wc -l < "$forge/calls.log" | tr -d ' ')"
chan="$fix/ss-chan.sh"
# shellcheck disable=SC2016 # the stub's own $1
printf '#!/usr/bin/env bash\n[ "$1" = text ] && echo "Ich schreibe den Kanal-Text heute neu."\n' > "$chan"
PLAYBOOK_CARRIER_TEXT_CMD="bash $chan" SS_SESSION=ss4 save --carrier ww3d/playbook#4 --transcript "$tx4"
expect 'channel: the further channel carries the rest, exit 0' 0 "$rc"
expect 'channel: the further channel carries the rest, no box open' 0 "$(SS_SESSION=ss4 list | grep -c '^- \[ \]')"
check_not_contains 'channel: with the command set, no not-checked line' 'further channel: not checked' "$out"
PLAYBOOK_CARRIER_TEXT_CMD="false" SS_SESSION=ss4b save --carrier ww3d/playbook#4 --transcript "$tx4"
check_contains 'channel: a failing command is named, not fatal' 'further channel: not checked (PLAYBOOK_CARRIER_TEXT_CMD failed' "$out"
expect 'channel: a failing command keeps the exit of the boxes, 0' 0 "$rc"
check_contains 'channel: the box the channel would hold stays open' 'Kanal-Text' "$(SS_SESSION=ss4b list)"
body ww3d_playbook_8 'Siehe #999'
SS_SESSION=ss4c save --carrier ww3d/playbook#8 --transcript "$tx4"
check_contains 'haystack: an unreadable linked issue is a line, not an error' 'linked not read: ww3d_playbook_999' "$out"
expect 'haystack: an unreadable linked issue keeps exit 0' 0 "$rc"

# Read errors: exit 2 and what was missing.
SS_SESSION=ss5 save --carrier ww3d/playbook#404 --transcript "$tx4"
expect 'error: an unreadable carrier is exit 2' 2 "$rc"
check_contains 'error: it names the carrier' 'carrier not readable: ww3d/playbook#404' "$out"
SS_SESSION=ss5 save --transcript "$fix/no-such.jsonl"
expect 'error: a missing transcript is exit 2' 2 "$rc"
check_contains 'error: it names the transcript' 'transcript not readable' "$out"
SS_SESSION=ss5 save --carrier 'not a carrier'
expect 'error: a malformed carrier is exit 2' 2 "$rc"
mkdir -p "$fix/ss-nojq"
out="$(cd "$proj" && PATH="$fix/ss-nojq" CLAUDE_PROJECT_DIR="$proj" CLAUDE_CODE_SESSION_ID=ss5 "$BASH" "$ss" save --transcript "$tx4" 2>&1)"; rc=$?
expect 'error: without jq exit 2' 2 "$rc"
check_contains 'error: it names jq' 'jq missing' "$out"

# Conditional fetch (ww3d/playbook#701): a body that did not change is not fetched again; a 304 stands in for the forge.
tx50="$fix/ss50.jsonl"; fresh; { human 'Bitte den Zwischenspeicher bauen.'; } > "$tx50"
body ww3d_playbook_50 'Siehe #51'
body ww3d_playbook_51 '## Open points
- [ ] erster Stand'
rm -rf "$fix/state-cache" "$forge/calls.log" "$forge/calls-304.log"
: > "$forge/calls-304.log"
SS_SESSION=ss50 save --carrier ww3d/playbook#50 --transcript "$tx50"
expect 'cache: the first save asks for the carrier and the linked issue, nothing is a 304' \
  '2 0' "$(grep -c 'issues/5[01]$' "$forge/calls.log") $(wc -l < "$forge/calls-304.log" | tr -d " ")"
check_contains 'cache: the first save reads the linked issue' 'erster Stand' "$(tail -n +2 "$fix/state-cache/ww3d_playbook_51.cache")"
expect 'cache: ETag and body are one file, so a pair cannot part' 'ww3d_playbook_51.cache 1' \
  "$(cd "$fix/state-cache" && echo *_51*) $(head -n 1 "$fix/state-cache/ww3d_playbook_51.cache" | grep -c '^W/"')"
SS_SESSION=ss50 save --carrier ww3d/playbook#50 --transcript "$tx50"
expect 'cache: the second save asks again, both answers are 304' '4 2' \
  "$(grep -c 'issues/5[01]$' "$forge/calls.log") $(wc -l < "$forge/calls-304.log" | tr -d ' ')"
expect 'cache: the second save keeps the same box as the first' '0 1' "$rc $(SS_SESSION=ss50 list | grep -c '^- \[ \]')"
body ww3d_playbook_51 '## Open points
- [ ] zweiter Stand'
SS_SESSION=ss50 save --carrier ww3d/playbook#50 --transcript "$tx50"
expect 'cache: a changed body is a 200, the other stays a 304' '1 3' \
  "$(grep -c 'issues/51$' "$forge/calls.log" | awk '{print $1 - 2}') $(wc -l < "$forge/calls-304.log" | tr -d ' ')"
check_contains 'cache: the changed body is the one read' 'zweiter Stand' "$(tail -n +2 "$fix/state-cache/ww3d_playbook_51.cache")"
# A cache that cannot be written is no error: the body is read without it.
rm -rf "$fix/state-cache"; : > "$fix/state-cache"
SS_SESSION=ss50 save --carrier ww3d/playbook#50 --transcript "$tx50"
expect 'cache: an unwritable cache folder does not fail the save' 0 "$rc"
rm -f "$fix/state-cache"

finish
