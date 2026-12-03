#!/usr/bin/env bash
# Shared setup of the ticks.sh hook suite sections (cases/ticks*.sh), sourced after harness.sh.
# No network and no real clock: gh is gh-double.sh over a world file, the channel a script over a JSON file, the
# clock TICKS_NOW, the session's tool call a transcript file.
# shellcheck shell=bash
# shellcheck disable=SC2016 # jq text, not shell
# shellcheck disable=SC2154 # hooks and fix come from harness.sh

ticks="$hooks/ticks.sh"
t="$fix/ticks"; mkdir -p "$t/bin" "$t/proj"
printf '#!/usr/bin/env bash\nexec bash "%s/tests/gh-double.sh" "$@"\n' "$hooks" > "$t/bin/gh"; chmod +x "$t/bin/gh"
# The time limit: a stand-in for timeout that logs its seconds and command; with "$GH_DOUBLE_WORLD.slow" it ends a gh
# call as the limit would (exit 124), without waiting.
printf '#!/usr/bin/env bash\n[ "$1" != -k ] || shift 2\necho "$1 $2" >> "%s/timeout.log"\nif [ "$2" = gh ] && [ -e "$GH_DOUBLE_WORLD.slow" ]; then exit 124; fi\nshift; exec "$@"\n' \
  "$t" > "$t/bin/timeout"; chmod +x "$t/bin/timeout"
export PATH="$t/bin:$PATH" GH_DOUBLE_WORLD="$t/world.json" CLAUDE_PROJECT_DIR="$t/proj" TICKS_TRANSCRIPT="$t/transcript.jsonl"
export TICKS_NOW="2026-11-20T12:00:00Z" TICKS_TIMEOUT=5
# The channel: status qNNN from channel.json.
printf '#!/usr/bin/env bash\n[ "$1" = status ] && jq -e --arg q "$2" ".[\\$q] // empty" "%s/channel.json" || exit 1\n' "$t" > "$t/channel.sh"
export PLAYBOOK_CARRIER_TEXT_CMD="bash $t/channel.sh"

tool_call() { ticks_tx_call "$1" "$TICKS_TRANSCRIPT"; }
comment() { # databaseId, author, createdAt, body [, lastEditedAt, editor]
  jq -nc --arg i "$1" --arg a "$2" --arg c "$3" --arg b "$4" --arg e "${5:-}" --arg ed "${6:-}" '{databaseId: ($i | tonumber), id: "C\($i)",
    url: "https://github.com/o/r/issues/1#issuecomment-\($i)", createdAt: $c, lastEditedAt: (if $e == "" then null else $e end),
    author: {login: $a}, editor: (if $ed == "" then null else {login: $ed} end), body: $b}'
}
issue() { # ref, createdAt, updatedAt, title, comments JSON array, timeline JSON array [, type]
  jq -nc --arg r "$1" --arg c "$2" --arg u "$3" --arg t "$4" --argjson cs "$5" --argjson tl "$6" --arg ty "${7:-Issue}" '{
    __typename: $ty, id: "I\($r)", url: ($r | capture("^(?<o>[^#]+)#(?<n>[0-9]+)$") | "https://github.com/\(.o)/\(if $ty == "PullRequest" then "pull" else "issues" end)/\(.n)"),
    author: {login: "alice"}, createdAt: $c, updatedAt: $u, title: $t, state: "OPEN", body: "Text des Traegers\n- [ ] Punkt",
    userContentEdits: {nodes: []}, comments: {nodes: $cs}, timelineItems: {nodes: $tl}}'
}
world_set() { jq "$1" "$GH_DOUBLE_WORLD" > "$GH_DOUBLE_WORLD.tmp" && mv "$GH_DOUBLE_WORLD.tmp" "$GH_DOUBLE_WORLD"; }

# The world: o/r#1 is the carrier, alice commented at 10:00 (the change), bot answered at 11:00 there; o/r#2 is real
# but foreign; pull request o/r#3 (11:30) referenced o/r#1 at 11:31; commit abc1234 was referenced at o/r#1 at 11:40,
# commit bad1234 at 09:00, before the change, whatever its git date says.
new_world() {
  local c1 tl1
  c1="[$(comment 100 alice 2026-11-20T10:00:00Z "Bitte X pruefen"), $(comment 101 bot 2026-11-20T11:00:00Z "X geprueft, passt")]"
  tl1='[{"__typename":"CrossReferencedEvent","id":"E1","createdAt":"2026-11-20T11:31:00Z","actor":{"login":"bot"},"source":{"__typename":"PullRequest","url":"https://github.com/o/r/pull/3"}},
        {"__typename":"ReferencedEvent","id":"E2","createdAt":"2026-11-20T11:40:00Z","actor":{"login":"bot"},"commit":{"oid":"abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}},
        {"__typename":"ReferencedEvent","id":"E3","createdAt":"2026-11-20T09:00:00Z","actor":{"login":"bot"},"commit":{"oid":"bad1234bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}}]'
  jq -n --argjson i1 "$(issue 'o/r#1' 2026-11-19T08:00:00Z 2026-11-20T11:40:00Z 'Traeger' "$c1" "$tl1")" \
        --argjson i2 "$(issue 'o/r#2' 2026-11-20T11:00:00Z 2026-11-20T11:00:00Z 'Fremd' '[]' '[]')" \
        --argjson i3 "$(issue 'o/r#3' 2026-11-20T11:30:00Z 2026-11-20T11:30:00Z 'Fix fuer X' '[]' '[]' PullRequest)" '{
    user: "bot", issues: {"o/r#1": $i1, "o/r#2": $i2, "o/r#3": $i3},
    commits: {"abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa": {sha: "abc1234aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", commit: {message: "fix: X"}, author: {login: "bot"}, html_url: "https://github.com/o/r/commit/abc1234", pulls: []},
              "bad1234bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb": {sha: "bad1234bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", commit: {message: "fix: X, rueckdatiert", author: {date: "2026-11-20T11:50:00Z"}, committer: {date: "2026-11-20T11:50:00Z"}}, author: {login: "bot"}, html_url: "https://github.com/o/r/commit/bad1234", pulls: []}},
    search: []}' > "$GH_DOUBLE_WORLD"
  rm -f "$GH_DOUBLE_WORLD.down" "$GH_DOUBLE_WORLD.calls" "$GH_DOUBLE_WORLD.patched" "$GH_DOUBLE_WORLD.down-path" "$GH_DOUBLE_WORLD.slow"
  jq -n '{q900: {status: "beantwortet", erstelltAm: "2026-11-20T10:30:00Z", issue: "o/r#1", nachrichten: [{at: "2026-11-20T11:05:00Z", von: "Mensch", text: "ja"}]},
          q901: {status: "offen", erstelltAm: "2026-11-20T10:30:00Z", issue: "o/r#2", nachrichten: []},
          q902: {status: "offen", erstelltAm: "2026-11-20T08:00:00Z", issue: "o/r#1", nachrichten: []}}' > "$t/channel.json"
}
# A list of n boxes, each on o/r#1 with alice's comment at 10:00 as its change.
new_list() { # name, n -> view path
  local v="$t/$1.md" n="$2" i boxes=()
  rm -f "$t/$1.md" "$t/$1.json"; rm -rf "$t/proj/.agent"
  for ((i = 1; i <= n; i++)); do
    boxes+=("$(jq -nc --arg i "$i" '{key: "k\($i)", title: "Kasten \($i)", carriers: ["o/r#1"], lines: ["Zeile \($i)"],
      changes: [{carrier: "o/r#1", kind: "comment", serverId: "100", at: "2026-11-20T10:00:00Z", author: "alice", first: "Bitte X pruefen"}]}')")
  done
  printf '%s\n' "${boxes[@]}" | jq -s '{title: "Testliste", boxes: .}' > "$t/$1.spec.json"
  bash "$ticks" open "$v" "$t/$1.spec.json" >/dev/null
  printf '%s' "$v"
}
close() { bash "$ticks" close "$@" 2>&1; }
guard_says() { bash "$ticks" guard < /dev/null; }
mark_of() { grep -oE "^- \[.\] $2 " "$1" | sed -E 's/^- \[(.)\].*/\1/'; } # view, box id -> mark

# The restore list as restore-compact-state.sh builds it: a list of the cut for the session the read file is named
# for; the read file names it (lib/cutlist.sh).
restore_list() { # rendered, read file [, carriers of the last save...]
  local s="${2##*/}"; s="${s%-restore.md}"; mkdir -p "$t/match-$s"
  # shellcheck disable=SC2016 # the arguments expand in the inner shell
  bash -c 'rs_carriers=("${@:6}"); . "$1/lib/state.sh" && state_restore_list "$2" "$3" "$4" compact "$4" "" "$5"' _ \
    "$hooks" "$1" "$2" "$s" "$t/match-$s" "${@:3}"
}
cut_of() { sed -n 's/^List of this cut: \(.*\) - close its boxes there.*$/\1/p' "$1" | tr -d '\r'; } # read file -> list
side_of() { local v; v="$(cut_of "$1")"; printf '%s.json' "${v%.md}"; } # read file -> side list of its list
core_list() { # name, gate -> view path; K1 and K2 with their own core, made at 10:30
  local v="$t/$1.md"
  rm -f "$v" "${v%.md}.json"; rm -rf "$t/proj/.agent"
  jq -n --arg g "$2" '{title: "Kernliste", gate: $g, boxes: [
    {key: "a", title: "L1 promise: Ich baue den Zaehler fuer die Liste neu", rule: "core", core: "Ich baue den Zaehler fuer die Liste neu", at: "2026-11-20T10:30:00Z", kind: "promise"},
    {key: "b", title: "L2 human: Bitte den Lauf vor dem Merge wiederholen", rule: "core", core: "Bitte den Lauf vor dem Merge wiederholen", at: "2026-11-20T10:30:00Z", kind: "human"}]}' > "$t/$1.spec.json"
  bash "$ticks" open "$v" "$t/$1.spec.json" >/dev/null
  printf '%s' "$v"
}
