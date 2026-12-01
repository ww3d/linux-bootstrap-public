#!/usr/bin/env bash
# Hook suite section: the side list is replaced with a short, bounded retry where the rename fails (Windows: a reader
# holds the list open), and a replacement that fails for good ends save and ticks.sh with an exit other than 0, the
# temp file gone (ww3d/playbook#750, decision 15). No real clock: the pause between tries is 0, mv a stand-in.
# Run alone: bash .claude/hooks/tests/cases/ticks-replace.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../session-state-save-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../session-state-save-setup.sh"

# The stand-in for mv: the rename of a temp file over a side list (<list>.json.XXXXXX -> <list>.json) fails as
# Windows fails it while a reader holds the list; MV_FAIL tries in all (a number, or "all"), only where the temp file
# holds MV_IF (empty: every one). Every other mv is the real one.
cat > "$stub/mv" <<STUB
#!/usr/bin/env bash
src="\${@: -2:1}"; dst="\${@: -1}"
case "\$dst" in *.json) ;; *) exec "$(command -v mv)" "\$@" ;; esac
case "\$src" in "\$dst".??????) ;; *) exec "$(command -v mv)" "\$@" ;; esac
[ -z "\${MV_IF:-}" ] || grep -q -- "\$MV_IF" "\$src" || exec "$(command -v mv)" "\$@"
n=\$(( \$(cat "$fix/mv-fails" 2>/dev/null || echo 0) + 1 ))
if [ "\$MV_FAIL" = all ] || [ "\$n" -le "\$MV_FAIL" ]; then
  echo "\$n" > "$fix/mv-fails"
  echo "mv: cannot move '\$src' to '\$dst': Device or resource busy" >&2; exit 1
fi
exec "$(command -v mv)" "\$@"
STUB
chmod +x "$stub/mv"
export TICKS_REPLACE_RETRY=3:0
temps() { find "$1" -name '*.json.??????' 2>/dev/null | wc -l | tr -d ' '; } # folder -> the temp files left in it

echo "== ticks.sh: the side list is replaced at the second try, or the call ends with an exit other than 0 =="
tl="$fix/tr"; mkdir -p "$tl"; v="$tl/list.md"
jq -n '{title: "Liste", boxes: [{key: "a", title: "Kasten a"}, {key: "b", title: "Kasten b"}]}' > "$tl/spec.json"
bash "$hooks/ticks.sh" open "$v" "$tl/spec.json" > /dev/null 2>&1
ticks_tx_call toolu_r1 "$tl/tx.jsonl"
rm -f "$fix/mv-fails"
out="$(PATH="$stub:$PATH" MV_FAIL=1 TICKS_TRANSCRIPT="$tl/tx.jsonl" CLAUDE_PROJECT_DIR="$tl" \
  bash "$hooks/ticks.sh" close K1 ungeprueft 'kein Traeger erreichbar' --list "$v" 2>&1)"; rc=$?
expect 'replace: the first try fails, the second replaces the list, exit 0' '0 1' \
  "$rc $(jq '[.journal[] | select(.box == "K1")] | length' "$tl/list.json" | tr -d '\r')"
expect '  no temp file is left beside the list' 0 "$(temps "$tl")"
rm -f "$fix/mv-fails"; cp "$tl/list.json" "$tl/before.json"
out="$(PATH="$stub:$PATH" MV_FAIL=all TICKS_TRANSCRIPT="$tl/tx.jsonl" CLAUDE_PROJECT_DIR="$tl" \
  bash "$hooks/ticks.sh" close K2 ungeprueft 'kein Traeger erreichbar' --list "$v" 2>&1)"; rc=$?
if [ "$rc" -ne 0 ]; then ok 'replace fails for good: ticks.sh ends with an exit other than 0' "$rc"
else bad 'replace fails for good: ticks.sh ends with an exit other than 0' "$rc" 'not 0'; fi
expect '  it tried as often as TICKS_REPLACE_RETRY says' 3 "$(cat "$fix/mv-fails" 2>/dev/null)"
check_contains '  it says which list and why' "side list not replaced: $tl/list.json (Device or resource busy" "$out"
expect '  the temp file is removed' 0 "$(temps "$tl")"
expect '  the list is the one before the call' "$(cksum < "$tl/before.json")" "$(cksum < "$tl/list.json")"

echo "== save: a list that is not replaced ends save with an exit other than 0, before the cursor =="
# The case of ctrl-playbook-62 (ww3d/playbook#750, decision 15): the last write of the list, the one that adds the keys
# of the reading, failed; save went on and ended with exit 0 on the stand before.
txr="$fix/sr1.jsonl"; fresh
{ human 'Bitte die Liste nach dem Lauf neu schreiben.'; said 'Ich schreibe die Liste nach dem Lauf neu.'; } > "$txr"
rm -f "$fix/mv-fails"
PATH="$stub:$PATH" MV_FAIL=all MV_IF='"keys"' SS_SESSION=sr1 save --transcript "$txr"
case "$rc" in 0|3|4) bad 'replace fails for good at the keys: save ends with exit 2' "$rc" 2 ;; *) expect 'replace fails for good at the keys: save ends with exit 2' 2 "$rc" ;; esac
check_contains '  it says which list and why' 'side list not replaced: ' "$out"
expect '  the temp file is removed' 0 "$(temps "$proj/.agent/state/ticks/sr1")"
expect '  the cursor is not written' null "$(jq -c '.cursor // null' "$proj/.agent/state/sr1.json" 2>/dev/null | tr -d '\r' || echo null)"
rm -f "$fix/mv-fails"
PATH="$stub:$PATH" MV_FAIL=1 SS_SESSION=sr2 save --transcript "$txr"
case "$rc" in 0|3) ok 'replace fails once: save goes on as without the stand-in' "$rc" ;; *) bad 'replace fails once: save goes on as without the stand-in' "$rc" '0 or 3' ;; esac
expect '  the first try failed' 1 "$(cat "$fix/mv-fails" 2>/dev/null)"
expect '  the list holds the keys of the reading' true \
  "$(jq '(.keys // []) | length > 0' "$(find "$proj/.agent/state/ticks/sr2" -name 'cut-*.json' | head -n 1)" | tr -d '\r')"
expect '  no temp file is left' 0 "$(temps "$proj/.agent/state/ticks/sr2")"
rm -f "$stub/mv"
finish
