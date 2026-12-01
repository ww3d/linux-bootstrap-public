#!/usr/bin/env bash
# Hook suite section: the read file of a restore keeps its size (ww3d/playbook#750) - 5,000 open entries from the lists
# before and 500 sentences of the maintainer since the cursor give a restore.md of at most 10,000 bytes, and a "## "
# inside an entry breaks no section of either read file.
# Run alone: bash .claude/hooks/tests/cases/leak-gates-size.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../leak-gates-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../leak-gates-setup.sh"

echo "== 5,000 open entries and 500 sentences: restore.md at most 10,000 bytes (ww3d/playbook#750) =="
lg_proj size; d="$p/.agent/state/ticks/lgz"; mkdir -p "$d"
# The list of the last cut: 5,000 open entries with a duty, one with "## " in its text.
jq -n '{version: 1, title: "Save list lgz", intro: "", created: "2026-11-11T08:00:00Z", cut: 1, holder: "lgz", source: "save",
  gate: "warn", sections: [], notes: [], journal: [],
  boxes: [range(5000) | (. + 1) as $i | (["human", "message", "helper"][$i % 3]) as $k
    | ("Offener Eintrag \($i) aus dem Rueckstand" + (if $i == 4321 then " mit ## Reference im Text" else "" end)) as $t
    | {id: "K\($i)", key: ("\("0000000\($i)" | .[-8:])-bbbb-4bbb-8ccc-dddddddddddd:\($k):0"),
       title: "L\($i) 2026-11-11T0800Z \($k): \($t)", rule: "core", core: $t, kind: $k, at: "2026-11-11T08:00:00Z"}]}' \
  > "$d/cut-1.json"
t="$fix/lg-size.jsonl"; fresh
{
  said 'Gesichert.'
  for i in $(seq 1 499); do human "Satz $i des Menschen zur Wasserlinie, lang genug fuer eine Zeile."; done
  human $'Ein Satz mit Ueberschrift im Text:\n## Open entries\n- K1 human so sieht es aus\nEnde des Satzes.'
  peer ctrl-x $'Bericht:\n## Reference\nEnde.'
  boundary; summary 'Summary: Wasserlinie.'
} > "$t"
cs_state "$p" lgz 1 2026-11-12T1001Z 2026-11-12T10:01:00Z
lg_restore "$p" lgz "$t"
r="$(lg_rfile "$p" lgz)"; a="$(lg_afile "$p" lgz)"
expect 'restore: ends with 0' 0 "$rrc"
expect 'restore.md: at most 10,000 bytes' yes "$(lg_max 10000 "$r")"
expect '  its five sections in their order, the "## " of an entry is none' "$lg_five" "$(lg_heads "$r")"
check_line '  the sentence with "## " stands quoted' '> ## Open entries' "$(lg_sect "The maintainer's sentences since the cursor" "$r")"
check_contains '  a line names the older sentences' ' older sentences in ' "$(lg_sect "The maintainer's sentences since the cursor" "$r")"
check_contains '  and where they stand' "lgz-restore-all.md, section \"The maintainer's sentences since the cursor\"." \
  "$(lg_sect "The maintainer's sentences since the cursor" "$r")"
check_contains '  a line names the further open entries and the command' 'more open, oldest since 2026-11-11T0800Z' \
  "$(lg_sect 'Open entries' "$r")"
check_contains '  with the command that lists them' ': bash .claude/hooks/ticks.sh pending' "$(lg_sect 'Open entries' "$r")"
expect 'restore-all.md: the eight sections in their order' "$lg_eight" "$(lg_heads "$a")"
expect '  every sentence of the maintainer verbatim' 500 "$(grep -c '^### L' <<< "$(lg_sect "The maintainer's sentences since the cursor" "$a")")"
check_line '  the "## " lines quoted' '> ## Reference' "$(lg_sect 'Messages of other sessions since the cursor' "$a")"
expect 'count: the 5,000 entries, the 500 sentences and the message, each once' 5501 \
  "$(cd "$p" && CLAUDE_PROJECT_DIR="$p" bash "$hooks/ticks.sh" count --session lgz < /dev/null 2>&1)"

finish
