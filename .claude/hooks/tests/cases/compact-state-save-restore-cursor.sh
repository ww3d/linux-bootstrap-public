#!/usr/bin/env bash
# Hook suite section: restore-compact-state.sh, the history from the cursor of the last save
# Run alone: bash .claude/hooks/tests/cases/compact-state-save-restore-cursor.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../compact-state-save-restore-setup.sh
. "$here/compact-state-save-restore-setup.sh"

# --- from the cursor of the last save ---
tc="$fix/cs-cursor.jsonl"; fresh
{
  human 'Vor dem Cursor Albatrosfeder.'
  peer ctrl-a 'Vor dem Cursor Seehundbank.'
  agent toolu_v1 'Vor dem Cursor Helfer Kranichzug.'
  said 'Gesichert.'                                                                    # L5, the cursor
  human 'Nach dem Cursor bitte den Zebrafant pruefen.'
  summary 'This session is being continued from a previous conversation that ran out of context. Otterbau.'
  human 'This session is being continued from a previous conversation that ran out of context. Biberdamm.'
  human '<system-reminder>Erinnerung Lurchteich.</system-reminder>'
  js '<task-notification><summary>Background command "lauf" completed</summary></task-notification>'
  line "\"type\":\"user\",\"origin\":{\"kind\":\"task-notification\"},\"message\":{\"role\":\"user\",\"content\":$REPLY}"
  peer ctrl-b 'Peer-Satz Pelikan kurz vor der Verdichtung.'                           # L11
  agent toolu_n1 'Befund nach dem Cursor: der Grenzwert Fuchsbau ist falsch.'         # L12, L13
  said 'Ich baue den Grenzwert Fuchsbau neu.'                                          # L14
  boundary
  summary 'Summary: Fuchsbau. Pending Tasks: - Grenzwert Fuchsbau neu bauen'
  notice 'Hintergrund-Ergebnis Dachsfaehrte nach der Verdichtung.'                   # L17
} > "$tc"
cs_state "$cs_proj" cs30 5 2026-11-12T1005Z 2026-11-12T10:05:00Z
tool="$fix/cs-tool.sh"
# shellcheck disable=SC2016 # the stand-in tool script holds $1 and $2 as text for its own run
printf '%s\n' '#!/usr/bin/env bash' 'case "$1" in' \
  '  extra) printf "Zusatz Lachsfang\n  eingerueckt bleibt eingerueckt\n" ;;' \
  '  changed) printf "Kanal: Antwort Seidenreiher seit %s\n" "$2" ;;' 'esac' > "$tool"
out="$(PLAYBOOK_CARRIER_TEXT_CMD="bash $tool" cs_restore cs30 "$tc" 2>&1)"; rc=$?
expect 'cursor: rc 0' 0 "$rc"
r="$(cs_rfile cs30)"; f="$(cs_afile cs30)"; body="$(cat "$f" 2>/dev/null)"
expect 'cursor: the read file has its five sections in their order' "$cs_five" "$(cs_heads "$r")"
check_line "cursor: the read file holds the maintainer's sentence verbatim" '> Nach dem Cursor bitte den Zebrafant pruefen.' \
  "$(cs_sect "The maintainer's sentences since the cursor" "$r")"
expect 'cursor: the whole stand has the eight sections in their order' "$cs_eight" "$(cs_heads "$f")"
check_contains 'cursor: the history starts behind the cursor' 'Since the cursor: cursor: after L5 (uuid 00000005-aaaa-4bbb-8ccc-dddddddddddd).' "$body"
for w in Albatrosfeder Seehundbank Kranichzug; do
  check_not_contains "cursor: nothing before it ($w)" "$w" "$body"
  check_not_contains "cursor: nothing before it in the read file ($w)" "$w" "$(cat "$r" 2>/dev/null)"
done
hs="$(cs_sect "The maintainer's sentences since the cursor" "$f")"
check_line "cursor: the maintainer's sentence with line and time" '### L6 2026-11-12T1006Z' "$hs"
check_line "cursor: the maintainer's sentence whole, each line behind '> '" '> Nach dem Cursor bitte den Zebrafant pruefen.' "$hs"
for w in Otterbau Biberdamm Lurchteich 'Background command'; do
  check_not_contains "summary and system text: no maintainer sentence ($w)" "$w" "$hs"
  check_not_contains "summary and system text: no box ($w)" "$w" "$(cs_sect 'History without a carrier' "$f")"
done
ms="$(cs_sect 'Messages of other sessions since the cursor' "$f")"
check_line 'cursor: a message minutes before the compaction, with its sender' '### L11 2026-11-12T1011Z ctrl-b' "$ms"
check_line 'cursor: the message whole' '> Peer-Satz Pelikan kurz vor der Verdichtung.' "$ms"
hr="$(cs_sect 'Helper results since the cursor' "$f")"
check_line 'cursor: a helper result whole' '> Befund nach dem Cursor: der Grenzwert Fuchsbau ist falsch.' "$hr"
check_contains 'cursor: a background helper result after the compaction' 'Hintergrund-Ergebnis Dachsfaehrte nach der Verdichtung.' "$hr"
check_line 'cursor: an own promise the summary only carries stands as a box' \
  '- [ ] L14 2026-11-12T1014Z promise: Ich baue den Grenzwert Fuchsbau neu.' "$(cs_sect 'History without a carrier' "$f")"
cc="$(cs_sect 'Carriers changed since checked' "$f")"
check_line 'cursor: a save without carriers is said' 'Not checked: the last save named no carrier.' "$cc"
check_line 'further channel: its heading names the check time' 'Further channel (PLAYBOOK_CARRIER_TEXT_CMD changed 2026-11-12T1005Z):' "$cc"
check_line 'further channel: its output in the section' '> Kanal: Antwort Seidenreiher seit 2026-11-12T1005Z' "$cc"
ta="$(cs_sect 'Tool additions' "$f")"
check_line 'tool additions: the output verbatim' '> Zusatz Lachsfang' "$ta"
check_line 'tool additions: indentation kept' '>   eingerueckt bleibt eingerueckt' "$ta"
# The background result after the compaction is a candidate of the next save.
use_forge "$fix/cs-forge"
(cd "$cs_proj" && PATH="$forge_bin:$PATH" SS_FORGE="$forge" TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$cs_proj" \
  CLAUDE_CODE_SESSION_ID=cs30 bash "$hooks/session-state.sh" save --transcript "$tc" >/dev/null 2>&1)
check_contains 'background helper result: a box of the next save' 'Dachsfaehrte' "$(cat "$cs_proj/.agent/state/cs30-save.md" 2>/dev/null)"

# Each run writes the file anew; no older version stays.
cs_state "$cs_proj" cs31 5 2026-11-12T1005Z 2026-11-12T10:05:00Z
cs_restore cs31 "$tc" >/dev/null 2>&1
fresh; { human 'Zweiter Lauf Kormoranfeder.'; } > "$fix/cs-second.jsonl"
rm -f "$cs_proj/.agent/state/cs31.json"
cs_restore cs31 "$fix/cs-second.jsonl" >/dev/null 2>&1
body="$(cat "$(cs_afile cs31)" 2>/dev/null)"
check_contains 'second run: the new content' 'Zweiter Lauf Kormoranfeder.' "$body"
check_contains 'second run: the new content in the read file' 'Zweiter Lauf Kormoranfeder.' "$(cat "$(cs_rfile cs31)" 2>/dev/null)"
check_not_contains 'second run: no text of the first' 'Pelikan' "$(cs_sect 'Messages of other sessions since the cursor' "$(cs_afile cs31)")"
check_contains 'second run: an open box of the first comes again, passed on' 'Pelikan kurz vor der Verdichtung. (weitergereicht, 1x)' "$body"
expect 'second run: the two read files, the lists of both cuts' "$(cs_afile cs31) $(cs_rfile cs31) cut-1.json cut-2.json" \
  "$(echo "$cs_proj"/.agent/state/cs31*restore*) $(cd "$cs_proj/.agent/state/ticks/cs31" && echo cut-*.json)"

# A restore built anew for the same stand (a second compaction) keeps a box closed with the tool closed, and the
# guard no longer counts it (ww3d/playbook#734).
cs_restore cs52 "$fix/compact-state.jsonl" >/dev/null 2>&1
f52="$(cs_rfile cs52)"
cs52_open() { (CLAUDE_PROJECT_DIR="$cs_proj" bash "$hooks/ticks.sh" guard --list "$f52" < /dev/null 2>/dev/null); }
k52="$(cs52_open)"
expect 'second compaction: the read file lists K1 open' 1 "$(grep -c '^- K1 ' "$f52")"
: > "$fix/cs52-tool.jsonl"; ticks_tx_call toolu_cs52_K1 "$fix/cs52-tool.jsonl"
(TMPDIR="$cs_tmp" CLAUDE_PROJECT_DIR="$cs_proj" TICKS_TRANSCRIPT="$fix/cs52-tool.jsonl" \
  bash "$hooks/ticks.sh" close K1 ungeprueft 'im Test geschlossen' --list "$f52" >/dev/null 2>&1)
expect 'second compaction: the tool closed one box' "$((k52 - 1))" "$(cs52_open)"
cs_restore cs52 "$fix/compact-state.jsonl" >/dev/null 2>&1
expect 'second compaction: the box stays closed in the whole stand' 0 "$(grep -c '^- \[ \] K1 ' "$(cs_afile cs52)")"
expect 'second compaction: the read file lists it no more' 0 "$(grep -c '^- K1 ' "$f52")"
expect 'second compaction: the guard does not count it' "$((k52 - 1))" "$(cs52_open)"

# Fourteen messages and ten helper results since the cursor, each whole: no cap, nothing left out.
long="$(printf '%2500s' '' | tr ' ' w)"
t14="$fix/cs-14-10.jsonl"; fresh
{
  said 'Gesichert.'
  for i in $(seq 1 14); do peer "ctrl-p$i" "Nachricht $i Anfang $long Ende $i."; done
  for i in $(seq 1 10); do agent "toolu_h$i" "Helfer $i Anfang $long Ende $i."; done
  boundary
} > "$t14"
cs_state "$cs_proj" cs32 1 2026-11-12T1001Z 2026-11-12T10:01:00Z
cs_restore cs32 "$t14" >/dev/null 2>&1
f="$(cs_afile cs32)"
ms="$(cs_sect 'Messages of other sessions since the cursor' "$f")"; hr="$(cs_sect 'Helper results since the cursor' "$f")"
expect '14 messages: each an entry' 14 "$(grep -c '^### L' <<<"$ms")"
expect '10 helper results: each an entry' 10 "$(grep -c '^### L' <<<"$hr")"
n=0; for i in $(seq 1 14); do has_line "> Nachricht $i Anfang $long Ende $i." "$ms" && n=$((n + 1)); done
expect '14 messages: each word for word, uncut' 14 "$n"
n=0; for i in $(seq 1 10); do has_line "> Helfer $i Anfang $long Ende $i." "$hr" && n=$((n + 1)); done
expect '10 helper results: each word for word, uncut' 10 "$n"
check_not_contains 'no entry left out' 'left out' "$(cat "$f" 2>/dev/null)"
expect 'the read file stays at most 10,000 bytes beside them' yes \
  "$([ "$(wc -c < "$(cs_rfile cs32)" | tr -d ' ')" -le 10000 ] && echo yes || echo no)"

# The tool additions: a failing command and one over the time limit are said; the rest of the file stays.
printf '#!/usr/bin/env bash\nexit 7\n' > "$fix/cs-tool-fail.sh"
PLAYBOOK_CARRIER_TEXT_CMD="bash $fix/cs-tool-fail.sh" cs_restore cs33 "$tc" >/dev/null 2>&1
check_contains 'tool additions: a failure is said' 'tool additions: not checked (PLAYBOOK_CARRIER_TEXT_CMD extra failed, exit 7)' \
  "$(cs_sect 'Tool additions' "$(cs_afile cs33)")"
# A timeout stand-in answers 124 for the tool's extra call, as the real one does at its limit.
cs_to="$fix/cs-timeout"; mkdir -p "$cs_to"
printf '#!/usr/bin/env bash\ncase " $* " in *" extra "*) exit 124 ;; esac\nexec "%s" "$@"\n' "$(command -v timeout)" > "$cs_to/timeout"
chmod +x "$cs_to/timeout"
PLAYBOOK_CARRIER_TEXT_CMD="bash $tool" cs_restore cs34 "$tc" "$cs_to:$PATH" >/dev/null 2>&1
f="$(cs_afile cs34)"
check_contains 'tool additions: the time limit is said' 'tool additions: not checked (PLAYBOOK_CARRIER_TEXT_CMD extra timed out after ' \
  "$(cs_sect 'Tool additions' "$f")"
check_contains 'tool additions: the time limit keeps the rest' 'Peer-Satz Pelikan' "$(cat "$f" 2>/dev/null)"
# 137, the KILL of `timeout -k`, is said as the time limit too.
sed -i 's/exit 124/exit 137/' "$cs_to/timeout"
PLAYBOOK_CARRIER_TEXT_CMD="bash $tool" cs_restore cs35 "$tc" "$cs_to:$PATH" >/dev/null 2>&1
check_contains 'tool additions: a killed call is said as the time limit' 'tool additions: not checked (PLAYBOOK_CARRIER_TEXT_CMD extra timed out after ' \
  "$(cs_sect 'Tool additions' "$(cs_afile cs35)")"

finish
