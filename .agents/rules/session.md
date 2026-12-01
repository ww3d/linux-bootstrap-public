---
trigger: session
read-before: giving the read receipt by hand, or receiving a pasted text with a version line
budgetTokens: 1300
---

Read before: giving the read receipt by hand, or receiving a pasted text with a version line

## Pasted Texts and Compaction

**A pasted text whose version line** names an older playbook version than the read receipt is named
in the answer to it — mid-chat too —, with the current version.

**After a compaction or a `/clear`, read the restore file in full before the next step**
(`.agent/state/<session>-restore.md`, written by the restore hook; it comes before the summary), and the session's
start order where its tool keeps one; a successor after a switch reads its restore file the same way.
Where the tool that started it left the file `.agent/succession.json` naming the predecessor, the start writes the
restore file itself and locks the session until it is read; without that file the successor runs `bash
.claude/hooks/session-state.sh restore --from <carrier>` itself. Where the predecessor did not save, the file is
made from its transcript. The restore file holds at most 10,000 bytes: from the cursor of the last save the step,
the maintainer's newest sentences verbatim and the open entries one line each; `<session>-restore-all.md` beside it
holds everything verbatim, and `bash .claude/hooks/ticks.sh pending` lists every open entry. Carry each box to a
carrier or close it with the tool (`bash .claude/hooks/ticks.sh close`): done with a reference, read with the ids of the changes and a sentence why nothing
is to do, or set aside (`abgelegt`) with a reason of its own where a box is no order and no open point. The tool
checks the evidence and writes it itself; a tick set by hand counts as open. What does not end this way, an
unchecked box too, stands again in the list of the next cut, at the successor as well. After three holds at the
turn end without progress the tool passes the rest on (`weitergereicht`) itself and reports the cut red. A
set-aside sentence of the maintainer reaches the maintainer as a purple card. Own sentences (promise, done,
decision, revoke) carry no duty by hand: they raise no warning and count only with `--own`; open through three cuts,
the tool lets them expire into `expired.md`. An input open through three cuts that no carrier holds and no own later
rc call settled turns old open: no duty, counted only with `--old`. Each entry shows a short id (`in-` and eight
characters); written at a carrier, it closes the entry at the next save. `save` ends with exit 0 once coverage and balance hold, open entries or
not; exit 4 names the break of its self-check and leaves the cursor. For a session kind with `atMark:
compact`, `save` checks the state of every reference in
the pairs and open boxes itself; a helper then checks the pair file `.agent/state/<session>-pairs.md` with
`.claude/skills/chat-handoff/reference/pair-check.md` (at least 8 pairs), and the session corrects every finding at
its carrier. Where a kind sets `saveEvery`, the reminder hook says "Sichern faellig" once the last save with exit 0
is older than that: save then and close the boxes, so the list stays small.

## Session Receipt

Where no hook shows the read receipt, the first answer after a start or a compaction carries it by
hand, strictly in this form, inside a `diff` fence:

```diff
── Read receipt ──────────────────────────────
Playbook 24.0.2 | Core
+ AGENTS.md    24.0.2   78e818b   read
+ CLAUDE.md    (repo)   04ad8f8   read
+ pr.md        24.0.2   05e9a80   read (rule)
Rules 1 of 7 read · Skills 6 · Stop hook on
Memory: 19 entries
──────────────────────────────────────────────
```

`+ … read` only for a file read in full; `CLAUDE.md`, and an `AGENTS.md` it imports, count as read
once the start loaded them, after a compaction too. The version is the playbook's; the repo's
`CLAUDE.md` and a local rule carry `(repo)`. `Rules` counts the rule files read in the session,
`Stop hook` says `on` or `off (<reason>)`, and what the environment cannot see reads
`— (not available in this environment)`. A rule file read later gets only its line, never the block
again. Nothing but the line of **Hooks not running** comes before the receipt, and a session whose first answer lacks it is ended there.

**Hooks not running:** where the repo has a `.claude/settings.json` and no context line of the start hook
begins with `[hooks ok]`, the first line of the first answer, before the receipt, reads `Hooks laufen nicht — Waechter aus`,
followed by the check: `/hooks` lists what is registered, and on Windows Claude Code must find Git Bash (else set
`CLAUDE_CODE_GIT_BASH_PATH`); the receipt then says `Stop hook off (no start hook)`. A sub-agent skips this line.
