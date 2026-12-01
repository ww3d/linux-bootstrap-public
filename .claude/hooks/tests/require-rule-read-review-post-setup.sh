# shellcheck shell=bash
# Shared setup of the require-rule-read-review-post sections under cases/, sourced after harness.sh.
# shellcheck disable=SC2154 # fix, gate_tmp, repo_root and ruleread come from harness.sh
# shellcheck disable=SC2034 # the variables below are read by the section files that source this one

rv_root="$fix/rv-root"
mkdir -p "$rv_root/.agents/rules" "$rv_root/.claude/skills/pr-poll-review"
for r in review evidence; do printf -- '---\ntrigger: %s\n---\n' "$r" > "$rv_root/.agents/rules/$r.md"; done
printf -- '---\nname: pr-poll-review\n---\n' > "$rv_root/.claude/skills/pr-poll-review/SKILL.md"
ghstub="$fix/ghstub"; mkdir -p "$ghstub"
cat > "$ghstub/gh" <<'STUB'
#!/usr/bin/env bash
[ -z "${STUB_GH_LOG:-}" ] || printf '%s\n' "$*" >> "$STUB_GH_LOG"
[ -z "${STUB_GH_FAIL:-}" ] || exit 1
# The review list of the round gate: no reviews yet, so no round is counted.
case "$*" in *"/reviews"*) echo '[]'; exit 0 ;; esac
printf '%s\n' "${STUB_GH_OUT:-}"
STUB
chmod +x "$ghstub/gh"
head_a="$(printf 'a%.0s' {1..40})"; head_b="$(printf 'b%.0s' {1..40})"
rv_last="$fix/rv-last.out"
rv_verdict() { # transcript, tool, tool_input json, gh stdout, [gh fails] [project dir] [extra markers] [gh log file]
  local sid out rc root="${6:-$rv_root}" m
  sid="$(next_sid)"
  mkdir -p "$gate_tmp/claude-rule-gate"; : > "$gate_tmp/claude-rule-gate/${sid}-read-main-review"; : > "$gate_tmp/claude-rule-gate/${sid}-read-main-evidence"
  for m in ${7:-}; do : > "$gate_tmp/claude-rule-gate/${sid}-read-main-${m}"; done
  out="$(printf '%s' "$(tool_event "$1" "$2" "$3" "$sid")" \
    | TMPDIR="$gate_tmp" CLAUDE_PROJECT_DIR="$root" PATH="${RV_PATH:+$RV_PATH:}$ghstub:$PATH" STUB_GH_OUT="$4" STUB_GH_FAIL="${5:-}" STUB_GH_LOG="${8:-}" bash "$ruleread" 2>&1)"; rc=$?
  printf '%s' "$out" > "$rv_last"
  if   has_text '"permissionDecision":"deny"' "$out"; then printf 'DENY'
  elif [ -z "$out" ] && [ "$rc" = 0 ]; then printf 'ALLOW'
  elif has_text 'systemMessage' "$out" && [ "$rc" = 0 ]; then printf 'WARN'
  else printf 'ERR(rc=%s)' "$rc"; fi
}
gh_url="${head_a}" # what the stub prints for `gh api repos/o/r/pulls/5 --jq .head.sha`

gh_log="$fix/gh-args.log"
gh_args() { # tool_input json -> the first gh call of the hook (the forge is asked for a PR with a skill line only)
  : > "$gh_log"
  rv_verdict "$fix/review-head-5-and-352.jsonl" Bash "$1" "$gh_url" "" "" "" "$gh_log" >/dev/null
  head -n1 "$gh_log"
}

# A post that names no repository takes the one of the origin remote (https and ssh spelling).
rv_git="$fix/rv-git"
mkdir -p "$rv_git/.agents/rules" "$rv_git/.claude/skills/pr-poll-review"
for r in review evidence; do printf -- '---\ntrigger: %s\n---\n' "$r" > "$rv_git/.agents/rules/$r.md"; done
printf -- '---\nname: pr-poll-review\n---\n' > "$rv_git/.claude/skills/pr-poll-review/SKILL.md"
git -C "$rv_git" init -q
git -C "$rv_git" remote add origin https://github.com/o/r.git

# A root with the controller and review rules and the skill's references:
# a dismissal owes controller.md alone, a post all of them.
dm_root="$fix/dm-root"
mkdir -p "$dm_root/.agents/rules" "$dm_root/.claude/skills/pr-poll-review/reference" "$dm_root/.claude/skills/controller-mode"
for r in pr controller review evidence; do printf -- '---\ntrigger: %s\n---\n' "$r" > "$dm_root/.agents/rules/$r.md"; done
printf -- '---\nname: pr-poll-review\n---\n' > "$dm_root/.claude/skills/pr-poll-review/SKILL.md"
for r in gates checks; do printf '# %s\n' "$r" > "$dm_root/.claude/skills/pr-poll-review/reference/$r.md"; done
dm() { # command, [markers], [tool], [transcript] -> the verdict with only the markers given read
  local sid out rc m js_cmd
  sid="$(next_sid)"; mkdir -p "$gate_tmp/claude-rule-gate"
  for m in ${2:-}; do : > "$gate_tmp/claude-rule-gate/${sid}-read-main-${m}"; done
  js "$1"; js_cmd="$REPLY"
  out="$(printf '%s' "$(tool_event "${4:-$nr}" "${3:-Bash}" "{\"command\":${js_cmd}}" "$sid")" \
    | TMPDIR="$gate_tmp" CLAUDE_PROJECT_DIR="$dm_root" PATH="$ghstub:$PATH" STUB_GH_OUT="$gh_url" bash "$ruleread" 2>&1)"; rc=$?
  printf '%s' "$out" > "$rv_last"
  if   has_text '"permissionDecision":"deny"' "$out"; then printf 'DENY'
  elif [ -z "$out" ] && [ "$rc" = 0 ]; then printf 'ALLOW'
  elif has_text 'systemMessage' "$out" && [ "$rc" = 0 ]; then printf 'WARN'
  else printf 'ERR(rc=%s)' "$rc"; fi
}
nr="$fix/rule-no-receipt.jsonl"
all_read='pr review evidence skill-pr-poll-review-gates skill-pr-poll-review-checks'
rv5='repos/o/r/pulls/5/reviews'
# A CR goes into the text through a variable: Git Bash drops one written as $'\r' inside $( ).
cr=$'\r'
