#!/usr/bin/env bash
# Shared setup of the save-restore-gaps*.sh sections, sourced after harness.sh: the stand-ins for gh and the channel,
# the world of the forge double, session-state.sh calls, the work lists and a first transcript.
# No network: gh is gh-double.sh over a world file, the channel a script over a JSON file.
# shellcheck disable=SC2016 # jq text and commands as text, not shell
# shellcheck disable=SC2034,SC2154 # the sections read these variables, harness.sh sets the ones read here

g="$fix/gaps"; mkdir -p "$g/bin" "$g/proj/.agent/state" "$g/tmp/claude-rule-gate"
printf '#!/usr/bin/env bash\nexec bash "%s/tests/gh-double.sh" "$@"\n' "$hooks" > "$g/bin/gh"; chmod +x "$g/bin/gh"
printf '#!/usr/bin/env bash\n[ "$1" = status ] && jq -e --arg q "$2" ".[\\$q] // empty" "%s/channel.json" || exit 1\n' "$g" > "$g/channel.sh"
gate="$g/tmp/claude-rule-gate"
export GH_DOUBLE_WORLD="$g/world.json" TICKS_TIMEOUT=5 STATE_CACHE_DIR="$g/state-cache"
node() { # ref, type, state, body
  jq -nc --arg r "$1" --arg ty "$2" --arg st "$3" --arg b "$4" '{__typename: $ty, id: "I\($r)", state: $st, body: $b,
    url: ($r | capture("^(?<o>[^#]+)#(?<n>[0-9]+)$") | "https://github.com/\(.o)/\(if $ty == "PullRequest" then "pull" else "issues" end)/\(.n)"),
    author: {login: "alice"}, createdAt: "2026-11-20T08:00:00Z", updatedAt: "2026-11-20T11:30:00Z", title: "T",
    userContentEdits: {nodes: []}, comments: {nodes: []}, timelineItems: {nodes: []}}'
}
carrier_body='Text des Traegers. Bau weiter an der Liste der Faelle.

## Open points

- [ ] Draft -> o/r#3 offen, wartet auf Review
- [ ] Own PR: #3 laeuft noch
- [ ] offen, wartet auf Frage 900
- [ ] -> o/r#2 ist offen
- [x] o/r#3 gemergt'
new_world() {
  jq -n --argjson i1 "$(node 'o/r#1' Issue OPEN "$carrier_body")" --argjson i2 "$(node 'o/r#2' Issue OPEN 'zwei')" \
    --argjson i3 "$(node 'o/r#3' PullRequest MERGED 'drei')" \
    '{user: "bot", issues: {"o/r#1": $i1, "o/r#2": $i2, "o/r#3": $i3}, commits: {}, search: []}' > "$GH_DOUBLE_WORLD"
  rm -f "$GH_DOUBLE_WORLD".down "$GH_DOUBLE_WORLD".down-path "$GH_DOUBLE_WORLD".calls
  jq -n '{q900: {status: "beantwortet", erstelltAm: "2026-11-20T10:30:00Z", issue: "o/r#1",
            nachrichten: [{at: "2026-11-20T11:05:00Z", von: "Mensch", text: "ja"}]}}' > "$g/channel.json"
}
ss() { # session, args... -> out, rc
  local s="$1"; shift
  out="$(cd "$g/proj" && PATH="$g/bin:$PATH" TMPDIR="$g/tmp" CLAUDE_PROJECT_DIR="$g/proj" CLAUDE_CODE_SESSION_ID="$s" \
    PLAYBOOK_CARRIER_TEXT_CMD="bash $g/channel.sh" bash "$hooks/session-state.sh" "$@" 2>&1)"; rc=$?
}
wl() { cat "$g/proj/.agent/state/$1-save.md" 2>/dev/null; }
# The list of the cut the save list names: the tool ticks there, the save list is not updated (lib/cutlist.sh).
wlc_view() { sed -n 's/^List of this cut: \(.*\) - close its boxes there.*$/\1/p' "$g/proj/.agent/state/$1-save.md" | tr -d '\r'; }
wlc() { cat "$(wlc_view "$1")" 2>/dev/null; }
wlc_side() { local v; v="$(wlc_view "$1")"; printf '%s.json' "${v%.md}"; }

tx="$g/s1.jsonl"; fresh
{ human 'Bau weiter an der Liste der Faelle.'; said 'Die Arbeit laeuft.'; } > "$tx"
