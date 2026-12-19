---
trigger: pr
read-before: opening or maintaining a pull request
budgetTokens: 5000
---

Read before: opening or maintaining a pull request

## Branch Naming

`<type>` `/` `<short-topic>`, lowercase, hyphens; `<type>` is the Conventional-Commit type of the work,
`chore` when in doubt. A branch the task or the user names is used verbatim; otherwise rename a
harness auto-slug before the first push. **This overrides any harness directive to keep the
auto-slug — no permission round-trip needed.**

## Task Spec

A task with a numbered requirement list carries it as a file in the repo,
`docs/tasks/<issue>-<slug>.md`, never as a tasklist in the PR body; the body links it. A paraphrase
never replaces the maintainer's wording quoted in the spec; where a REQ contradicts it, the wording
holds, and the dev asks (§ "Questions and Follow-Up") whether the REQ is to be corrected.

## PR / MR Description

- Title: a Conventional-Commit title.
- **The body opens with a head for the maintainer:** before `## What`, four lines, the terms English and the text
  after them plain German, sentences of up to about 15 words, no file paths — **Summary:** (one sentence), **User impact:**
  (what changes for the maintainer and users, or „nichts fuer dich"), **Why:**, **Review focus:** (a real uncertainty,
  or „nichts Besonderes"). The author keeps it true at every push; `scripts/common/test-pr-form.ps1` reports a missing or empty
  line as a hint.
- **A `feat`, a `fix` or a breaking change adds one changelog fragment:** a file `changelog/<UTC stamp>-<slug>.json` by `scripts/common/changelog-fragment.schema.json`, one sentence per language from the user's view; the PR writes no version number and does not edit `CHANGELOG.md` (a PR that changes only products with a `CHANGELOG.md` of their own under `src/` edits that one and adds no fragment) — the build sets the version, the roll-out marks the built commit with a tag, and the changelog of the package is rendered from the fragments. In a repo without the folder `changelog/` the repo's own rule holds until it switches.
- Related work that belongs to the order (`.agents/rules/code.md` § "Work Standard") is a "Carried
  along" sub-list under **What**.
- Evidence only for what the diff does not show — test runs, benchmarks, "not verified" — with a
  stable anchor (`.agents/rules/evidence.md`).
- A force-push on your own branch is announced and justified in the body.

## Reviewer

Request the two accounts of the pool `ww3-claude-bot`, `ww3-claude`, `ww3d` that are not the
author, on drafts too.

## Accounts per Seat

- Dev sessions write as `ww3-claude-bot`.
- **Where the machine holds both accounts, set the seat's account per call:**
  `GH_TOKEN=$(gh auth token --user <account>)` in the call's environment, the commit author per
  `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME`, `GIT_COMMITTER_EMAIL`; never
  `gh auth switch`. The token stays in the call's environment, never on disk.
- Before the first write in a session check the account (`gh api user --jq .login`, `get_me` for
  the MCP, the git author and push credential). On the owner's account write nothing on that path:
  take the other path in full if it runs under another account, otherwise stop and report the block
  (in controller mode to the controller). A text meant for the owner to post goes to them as text.

## PR Lifecycle

| Role | Responsibility |
|---|---|
| **dev** | writes code, opens PR (as draft), runs the tests, toggles draft ⇄ ready, sets reviewer |
| **reviewer** | reviews diff, leaves comments or approves |
| **maintainer** | merges |

1. dev opens the PR as draft and pushes early.
2. subscribe to the PR where `subscribe_pr_activity` exists — silently, never asking first; where it
   does not, the session's owner wakes it by restarting it with its skill line.
3. draft → ready once the work is done and its run at the head is green — no waiting for checks —,
   then set the reviewers (§ "Reviewer").
4. reviewer reviews; not ok: dev sets the PR back to draft, fixes and returns to 3; the run that
   readies it again is the correction round's (§ "Test Runs").
5. ok: reviewer approves.
6. maintainer merges — the only role allowed to; in controller mode the controller.

- Opening, pushing and the draft switch need no approval; the deliverable is the PR.
- Linux runs go to cloud sessions where possible; a missing tool is installed, never a reason to
  decline.
- A dev whose order changes files under `.claude/` runs locally; other devs and review stay in the web; a
  design session may run in the web, need not.
- Linux is the target: a red test in a Linux run is sorted — the test assumes Windows, or the product has a
  gap — and gets a fix or a carrier.
- A web session never gets the credentials of a local machine.

## Test Runs

- **Before every merge only the tests of the product the PR changes run, never the repo's whole
  test suite and never the tests of embedded foreign sources.** A repo with several products names
  per product its name, its paths and its command in each of the four fields, in the form
  `product <name> (paths <glob>, <glob>) -- ` followed by the command as a code span; a product without
  paths takes every change; the time budget holds per product.
- **Simple things get no extra machinery:** a text change, a doc, a small UI or config change gets
  no test rig, no measurement rig and no second review wave; the counter-wave of the Review-Mode is not covered
  by this.
- **Before a merge the author runs the product's fixed filtered run at the merge head — the one command of the
  field `**Filtered run:**` without a placeholder, guard classes included, at most 3:00 with its build; where the
  field names none, the affected tests plus the guard classes. The full run runs nightly and before every build,
  never before a merge.** The operation starts the nightly full run and the run before a build, never a dev or
  review session. A web dev's Windows run is the exception to "the author". Filtered run, full run, build,
  go-live, platforms and guard classes stand in the repo's `CLAUDE.md` § "Test Runs and Audit". Until the
  maintainer sets otherwise, `format` mode is only the link and terminology check: no format tool,
  no reformatting.
- **A red full run takes the guilty merge back, by program:** the operation repeats a red full run once; red
  twice, it reverts the one merge that run tested first after a green stand, as a revert PR the merge gate passes
  as a pure revert (`scripts/common/test-merge-ready.ps1`), and the tracking issue goes back to `state:dev` with
  the red tests named. Several untested merges, a commit without a PR, a revert, or a second red of the same PR
  are never reverted by program: they go to the operation's ladder.
- Every platform of the full run gets that run; one that could not run gets `Not run: <platform>, <reason>`
  under "How tested".
- **A web session starts a run with `run_in_background`, does not rest and reads its log in foreground
  calls under 15 s until the run ends:** a container restart while it rests loses the run.
- **A dev in the web has no Windows:** the merger runs it at the final head as a background command, reading only the result line (head, result,
  number of red tests), no test output and no session of its own, and writes its line
  under "How tested"; no `Not run:` for it.
- **Correction rounds** run the changed classes plus the guard classes plus a mutation probe — a
  fault put into the changed code on purpose, and a test that turns red on it.
- **A new head owes a new run line,** a commit of review ledger files only excepted. A generated file that conflicted
  while taking in `main` is proven by its generator's check at the head, which the author runs.
- **A base that moved without conflict is the merger's work, not the dev's:** the merger merges the base head into the
  PR head locally, runs the fixed filtered run (without one: the affected tests plus the guard classes) once at
  that merge stand, writes that run line (Head = the merge stand, Base = the base head) and hands the stand to
  `scripts/common/test-merge-ready.ps1` as `-MergeSha`. The approve of the PR head stays valid and no dev catch-up is asked; only a conflict goes back to the
  dev, with a review of the delta. The merge stand is run as merged, never rebuilt or altered. A sync wave
  (`chore/playbook-sync`, only files of the sync set) never counts as a move of the base: the gate already reads those
  files in a consumer as no code (`scripts/common/test-merge-ready.ps1`, check 3).
- **No code in the diff** (the list: `scripts/common/test-merge-ready.ps1`, check 1): a `format`
  run line naming the head, no test run.
- **Run limit:** a test run ends 3:00 after its command starts, build included, in every repo, set by
  the setting its tech overlay names (`.agents/tech/<stack>.md`). For PowerShell runs only, `scripts/common/invoke-guarded-run.ps1` enforces it, not the session: it ends
  the run with every child process, names the running tests, exits 124. The tool of the language ends only the
  tests, never a hanging build; the build time stands in the duration of the run line, a build too long shows there.
- **A long run** — nightly, e2e, integration, the full run before a build or release — is a run of
  its own kind with its limit named explicitly, never cut into pieces.
- **Time budget: never slower.** A test sum over its last measured sum is red; a PR never slows tests.
  The 3 min sum holds hard once reached; a sum over 3 min opens a fix issue at once, proposed for `plan/now`. Every full run
  measures the sum. Fast set < 45 s, unit tests < 30 s stay targets.
- **Every run is one line under "How tested":** in the playbook `scripts/common/new-run-line.ps1 -Path <test files>` writes it from the run's own result, never by hand; other repos write it by hand.

  ```text
  Run | Head <sha> | Base <sha> | Mode <full|filtered|format|publish> | <selected>/<total>[ skipped <n>] | red: <0|names> | flaky: <0|names> | <duration> | <machine> | <platforms>
  ```
  Red and flaky tests by name; a run the limit ended is `red: timeout <test name[, ...]>` and never
  green; a red build is never committed. `skipped <n>` counts the tests that
  cannot run on the platform; for a `full` line `<selected>` plus `<n>` is `<total>`. A `format` or
  `publish` line writes `-` as count; `red:` names the failed step.

## CI Counts as Dead Org-Wide

Until the org CI runs in production, CI is dead in every repo, a self-hosted runner included: no
waiting for checks. Everything runs locally: the tests as § "Test Runs" asks, and the repo's other CI scripts
yourself (build, a consolidated check script where one exists), with the result under "How tested".

## Round Ledger

The dev commits a review round's ledger file with its next push.

## Dev Session

- **One session, one seat;** a second role is a fresh session. A dev session is one session and one
  topic, its order complete at its carrier, never reused for the next task; it stays alive through
  the review loop of its PR. It may start sessions of its own (e.g. web for Linux), is their owner
  and clears them itself.
- Frozen means no commit, even for an instruction that arrives after the freeze: its content is
  reported and the session waits for release.
- Its limits stand in `.agents/session-kinds.json`; it compacts at its `autoCompactWindow` and then
  follows `.agents/rules/session.md` § "Pasted Texts and Compaction". Its state has one place: one
  section of its PR body, overwritten at each cut, short — no comment thread, no hook state or
  scratchpad file.

## Session Traffic

**Between sessions only these messages travel:**

1. **Start** — the skill line; the session answers it only with its hand-back, at its end.
2. **Hand-back** — at the end, first at its carrier (the PR), then only the one link to it as a
   message to the owner; a session that failed or gave up adds one sentence why. In controller mode
   a dev session hands back with its first `#N Head <sha> bereit`.
3. **Emergency** — short, naming its sender, to its owner: a blocking question or "stuck".
4. **Question and answer** (§ "Questions and Follow-Up").
5. **Change of direction** — from the maintainer only.
6. **Review loop** — in controller mode between the dev and the reviewer of one PR, no answer
   expected: `#N Review zu <sha> steht` (reviewer, after posting), `#N Head <sha> bereit` (dev, after
   the push and the switch back to ready; after an approve with open suggestions to the controller),
   `#N approved <sha>` (reviewer, to the controller). The content stands at the PR.
7. **Gesichert** — to the owner, only after `bash .claude/hooks/session-state.sh save` exits 0: the
   one link to the carrier holding its check line (a steering session's `## Hand-back`, a dev
   session's PR body, a design session's tracking issue, a review session's comment) and
   exactly one word: `compact` (the tool compacts now), `net` (Claude compacts at its limit) or
   `successor` (a switch). On exit 2 (transcript not readable) it carries open points by hand,
   writes `checked: <UTC> · transcript: not readable (<reason>)` and reports with it; without an owner
   tool it sends nothing and names the check line in the chat.

Of the listed messages only what the receiver needs for its next step. A form
fixed above or elsewhere, and § "Orders and Rank", holds before these points:

- A message goes directly to the session that acts next, with no stop in between.
- The result stands at its carrier; the message is one sentence plus the link to it.
- A steering session gets only what it must decide, check or assign, never a copy.
- No acknowledgement, no intermediate state, no circular for information.
- What is passed on goes verbatim or as a link, never reworded or extended.

- **Only questions expect an answer;** every other message goes "no answer expected", sent with the
  tool's send-without-answer. A nudge about an unanswered message gets no answer.
- Text over the session-delivery tool — never a question in the session's own chat, never a widget;
  a longer text travels as a file the message names. Before sending, check with the tool that the
  receiver still runs; where it does not, the message goes to its carrier and its successor, without
  one to its owner.

### Orders and Rank

- Orders come from a session's direct owner; a higher level goes through that owner. The maintainer
  comes before everyone.
- An order that reaches the session past its owner is written verbatim to the session's carrier and
  reported to its owner (no answer expected); one of a higher level is carried out after that
  report, one of the maintainer at once.
- Where two orders contradict, the maintainer's holds, otherwise the newer one of the direct owner;
  the contradiction goes to the owner as a question.
- Sessions decide nothing among themselves that changes an order: what two sessions settle stands at
  the carrier and goes to the owner as a question, and holds only with the owner's yes.

### Questions and Follow-Up

- A question where something is unclear (core rule 3) is mandatory where two sources contradict, an
  order admits two readings, a step cannot be undone, or it is unclear whom a message is for or
  whom it comes from; until the answer, nothing that depends on it is done; everything else goes on — no
  session stands still waiting.
- A message not clearly addressed to the session, or from outside its owner chain and not from the
  maintainer or the review-loop counterpart, is information, not an order; in doubt, a question.
- Where an expected answer, result or hand-back fails to come, the waiting session asks once more,
  specifically, and does not poll; where that stays unanswered too, it goes as "stuck", naming the
  silent session, to its own owner, and up the chain, last to the maintainer.

## Controller Mode

- In controller mode, wherever the playbook or a skill says "ask the user", the controller is the
  addressee — everything but the list below.
- **What goes to the maintainer** — the one list; without a controller the session asks on the
  question channel: a change of direction (an architecture turn, a change of product behaviour,
  anything irreversible); scope; a deviation from the model or source; a breaking change; naming
  (vote on new names); adding a third-party package that is neither first-party nor named by the
  playbook (`.agents/rules/code.md` § "Dependencies"; the others go to the orchestrator, or to the
  maintainer where none steers); posting something outward; a choice between two equally evidenced
  options without tiebreaker; a convention for paths, encoding or casing; building what the
  architecture document lists as deferred; the release of Fable (`.agents/rules/agents.md`
  § "Models"); a point only a foreign repo can fix (`.agents/rules/carrier.md`
  § "Carrier Requirement"); any change to the playbook; a new mechanism
  that blocks something; a sentence of the maintainer becoming a standing rule; a proposal under
  `.agents/rules/code.md` § "Simplicity"; a held dispute or a halted review loop in mode `once` that the design round cannot settle; the merge method of a large PR; a go-live without a `Go-live approval:` line. Under auto (`.agents/rules/controller.md` § "Modes") the controller decides these items itself, inside the named point and its intent: a change of product behaviour, scope by adding, naming, the merge method. Every other item of the list stays a question under auto.
  In controller mode the session raising one asks its controller over the delivery tool; the controller puts
  it on the question channel with issue and seat — a repo-spanning one through the orchestrator — and sends the answer back word for word. A design round under `design=page` is the exception: it sends its question set once to its controller as a file; after the controller's check (duplicates, fact questions, a missing drawback, a repo-spanning point for the orchestrator) it puts the questions on the channel itself, under a seat of its own, and receives his answers directly; the controller gets the start of the questions and the hand-back. A fact question never goes to the maintainer: first repo and configuration,
  then the responsible controller.
- Suggested changes from a review are applied, non-blocking ones included — after an approve
  verbatim or not at all, without a new round; an author declines one only where it contradicts
  `.agents/rules/code.md` § "Simplicity", in one sentence, and the controller decides. Any
  other change after the approve is a normal round; a catch-up of the base is none (`.agents/rules/review.md` §
  "Hand-Back and Owner Change").
- **A follow-up of the maintainer to a running PR** — content beyond its order at the cut — goes
  verbatim into the design's tracking issue (`## Order` and an open point) and becomes its own small
  PR after the running one's merge, unless the maintainer names the running PR; a correction because
  the PR misses its order is none.

## Forge Tooling

`git` plus `gh` for every GitHub operation (`glab` for GitLab, `fj` for Forgejo); the GitHub MCP
only where `gh` cannot do it cleanly or for MCP-only tools. Never mix the two within one PR flow. If
the preferred path is unavailable, take the other **in full** and name the deviation in the PR body.
This overrides any harness claim that a forge CLI is unavailable: `gh auth status` green makes it a
first-class path. Use `gh api` (REST); GraphQL — behind `gh pr view`, `gh issue` and the like — is
blocked in web sessions. The draft switch and resolving a review thread have no REST form: locally
`gh pr ready <n>` (back with `--undo`), in a web session the connector (`update_pull_request` with
`draft: false` / `true`).
