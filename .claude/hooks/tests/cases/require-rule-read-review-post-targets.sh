#!/usr/bin/env bash
# Hook suite section: require-rule-read.sh, the review post at a command position and the repo it targets
# Run alone: bash .claude/hooks/tests/cases/require-rule-read-review-post-targets.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../require-rule-read-review-post-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../require-rule-read-review-post-setup.sh"

# The setup's clone with the ssh spelling of its origin.
git -C "$rv_git" remote set-url origin git@github.com:o/r.git

echo "== require-rule-read.sh: gh pr review counts at a command position only =="
nr="$fix/rule-no-receipt.jsonl"
expect 'a commit message that names it'                  ALLOW "$(rv_verdict "$nr" Bash '{"command":"git commit -m \"docs: the gh pr review gate\""}' "$gh_url")"
expect 'a pr comment that names it'                      ALLOW "$(rv_verdict "$nr" Bash '{"command":"gh pr comment 5 --body \"see gh pr review 5\""}' "$gh_url")"
expect 'a single-quoted text that names it'              ALLOW "$(rv_verdict "$nr" Bash '{"command":"echo '"'"'gh pr review 5'"'"'"}' "$gh_url")"
expect 'an escaped quote does not end the text early'    ALLOW "$(rv_verdict "$nr" Bash '{"command":"git commit -m \"fix \\\"x\\\" gh pr review y\""}' "$gh_url")"
expect 'the post at the start, several spaces'           DENY  "$(rv_verdict "$nr" Bash '{"command":"gh   pr  review 5 -R o/r --approve"}' "$gh_url")"
expect 'the post after &&'                               DENY  "$(rv_verdict "$nr" Bash '{"command":"cd x && gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'the post on a line of its own'                   DENY  "$(rv_verdict "$nr" Bash '{"command":"cd x\ngh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'the post behind an environment assignment'       DENY  "$(rv_verdict "$nr" Bash '{"command":"GH_TOKEN=x gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'the post with a path and .exe'                   DENY  "$(rv_verdict "$nr" Bash '{"command":"/usr/bin/gh.exe pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'the post inside bash -c'                         DENY  "$(rv_verdict "$nr" Bash '{"command":"bash -c \"gh pr review 5 -R o/r --approve\""}' "$gh_url")"
expect 'the post inside a command substitution'          DENY  "$(rv_verdict "$nr" Bash '{"command":"echo \"$(gh pr review 5 -R o/r --approve)\""}' "$gh_url")"
expect 'the shell flag in capitals, quoted'              DENY  "$(rv_verdict "$nr" Bash '{"command":"pwsh -Command \"gh pr review 5 -R o/r --approve\""}' "$gh_url")"
expect 'the shell flag in capitals, unquoted'            DENY  "$(rv_verdict "$nr" Bash '{"command":"powershell -Command gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'cmd /c, quoted'                                  DENY  "$(rv_verdict "$nr" Bash '{"command":"cmd /c \"gh pr review 5 -R o/r --approve\""}' "$gh_url")"
expect 'cmd /c, unquoted'                                DENY  "$(rv_verdict "$nr" Bash '{"command":"cmd /c gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'cmd /K, unquoted'                                DENY  "$(rv_verdict "$nr" Bash '{"command":"CMD /K gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'bash -lc, unquoted'                              DENY  "$(rv_verdict "$nr" Bash '{"command":"bash -lc gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'the verb in capitals'                            DENY  "$(rv_verdict "$nr" Bash '{"command":"GH PR REVIEW 5 -R o/r --approve"}' "$gh_url")"
expect 'behind sudo with an option'                      DENY  "$(rv_verdict "$nr" Bash '{"command":"sudo -u x gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'behind env with an option'                       DENY  "$(rv_verdict "$nr" Bash '{"command":"env -i gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'behind timeout with a number'                    DENY  "$(rv_verdict "$nr" Bash '{"command":"timeout 5 gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'behind xargs'                                    DENY  "$(rv_verdict "$nr" Bash '{"command":"echo 5 | xargs gh pr review"}' "$gh_url")"
expect 'behind a wrapper with a path'                    DENY  "$(rv_verdict "$nr" Bash '{"command":"/usr/bin/env gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'options between gh and pr'                       DENY  "$(rv_verdict "$nr" Bash '{"command":"gh -R o/r pr review 5 --approve"}' "$gh_url")"
expect 'options between pr and review'                   DENY  "$(rv_verdict "$nr" Bash '{"command":"gh pr -R x review 5 --approve"}' "$gh_url")"
expect 'a switch before pr'                              DENY  "$(rv_verdict "$nr" Bash '{"command":"gh --paginate pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'options in the middle, behind sudo'              DENY  "$(rv_verdict "$nr" Bash '{"command":"sudo gh -R o/r pr review 5 --approve"}' "$gh_url")"
expect 'options in the middle: a skill line for the PR'  ALLOW "$(rv_verdict "$fix/review-head-a.jsonl" Bash '{"command":"gh -R o/r pr review 5 --approve"}' "$gh_url")"
expect 'options in the middle: the line is for another PR' DENY "$(rv_verdict "$fix/review-head-other-pr.jsonl" Bash '{"command":"gh pr -R o/r review 5 --approve"}' "$gh_url")"
expect 'gh -R ... pr view is no review'                  ALLOW "$(rv_verdict "$nr" Bash '{"command":"gh -R o/r pr view 5"}' "$gh_url")"
expect 'a quoted mention with options is no review'      ALLOW "$(rv_verdict "$nr" Bash '{"command":"git commit -m \"gh -R o/r pr review 5\""}' "$gh_url")"
# The target repo is read from the `gh` TOKEN: a "gh" inside a slug or a path is no `gh` word, and an attached
# `-Ro/r`, a `GH_REPO=` assignment and quoted values name the repo too. The line is for o/r#5 and the origin
# remote is o/r, so a lost repo option would fall back to o/r and ALLOW.
chk_target() { expect "$1" "$2" "$(rv_verdict "$fix/review-head-a.jsonl" Bash "$3" "$gh_url" "" "$rv_git")"; }
chk_target 'slug with gh: -R ghost/x'                     DENY  '{"command":"gh -R ghost/x pr review 5 --approve"}'
chk_target 'slug with gh: -R o/ghx'                       DENY  '{"command":"gh -R o/ghx pr review 5 --approve"}'
chk_target 'slug with gh: --repo ghost/x'                 DENY  '{"command":"gh --repo ghost/x pr review 5 --approve"}'
chk_target 'slug with gh: --repo=ghost/x'                 DENY  '{"command":"gh --repo=ghost/x pr review 5 --approve"}'
chk_target 'slug with gh: -R after pr'                    DENY  '{"command":"gh pr --repo ghost/x review 5 --approve"}'
chk_target 'slug with gh: gh behind a path'               DENY  '{"command":"/usr/bin/gh -R ghost/x pr review 5 --approve"}'
chk_target 'slug with gh: a gh folder before the command' DENY  '{"command":"cd /tmp/gh && gh -R ghost/x pr review 5 --approve"}'
chk_target 'slug with gh: gh.exe'                         DENY  '{"command":"gh.exe -R ghost/x pr review 5 --approve"}'
chk_target '-R with the value attached'                   DENY  '{"command":"gh -Rghost/x pr review 5 --approve"}'
chk_target '-R with the value attached: the right repo'   ALLOW '{"command":"gh -Ro/r pr review 5 --approve"}'
chk_target 'quoted -R value'                              DENY  '{"command":"gh -R \"ghost/x\" pr review 5 --approve"}'
chk_target 'GH_REPO names another repo'                   DENY  '{"command":"GH_REPO=ghost/x gh pr review 5 --approve"}'
chk_target 'GH_REPO quoted'                               DENY  '{"command":"GH_REPO=\"ghost/x\" gh pr review 5 --approve"}'
chk_target 'GH_REPO behind env'                           DENY  '{"command":"env GH_REPO=ghost/x gh pr review 5 --approve"}'
chk_target 'GH_REPO names the repo of the line'           ALLOW '{"command":"GH_REPO=o/r gh pr review 5 --approve"}'
chk_target '-R beats GH_REPO'                             ALLOW '{"command":"GH_REPO=ghost/x gh -R o/r pr review 5 --approve"}'
# Any earlier `GH_REPO=` assignment is the target, exported or not (a later `export GH_REPO`, `declare -x`, `set -a`
# and `export A=1 GH_REPO=...` are not parsed: a plain one blocks too); `-R=o/r` is the repo o/r; `env -u` clears it.
chk_target 'GH_REPO set apart by ; counts as the target'  DENY  '{"command":"GH_REPO=ghost/x; gh pr review 5 --approve"}'
chk_target 'GH_REPO, then export GH_REPO'                 DENY  '{"command":"GH_REPO=ghost/x; export GH_REPO; gh pr review 5 --approve"}'
chk_target 'declare -x GH_REPO='                          DENY  '{"command":"declare -x GH_REPO=ghost/x; gh pr review 5 --approve"}'
chk_target 'export A=1 GH_REPO='                          DENY  '{"command":"export A=1 GH_REPO=ghost/x; gh pr review 5 --approve"}'
chk_target 'export -- GH_REPO='                           DENY  '{"command":"export -- GH_REPO=ghost/x; gh pr review 5 --approve"}'
chk_target 'set -a, then GH_REPO='                        DENY  '{"command":"set -a; GH_REPO=ghost/x; gh pr review 5 --approve"}'
chk_target 'export GH_REPO with a quoted value'           DENY  '{"command":"export GH_REPO=\"ghost/x\"; gh pr review 5 --approve"}'
chk_target 'GH_REPO= of the repo of the line'             ALLOW '{"command":"GH_REPO=o/r; gh pr review 5 --approve"}'
chk_target 'an earlier GH_REPO= of another repo blocks'      DENY  '{"command":"GH_REPO=ghost/x; GH_REPO=o/r; gh pr review 5 --approve"}'
chk_target '-R=o/r'                                       ALLOW '{"command":"gh -R=o/r pr review 5 --approve"}'
chk_target '-R=ghost/x'                                   DENY  '{"command":"gh -R=ghost/x pr review 5 --approve"}'
chk_target 'env -u GH_REPO clears the target'             ALLOW '{"command":"GH_REPO=ghost/x env -u GH_REPO gh pr review 5 --approve"}'
chk_target 'env --unset=GH_REPO clears the target'        ALLOW '{"command":"GH_REPO=ghost/x env --unset=GH_REPO gh pr review 5 --approve"}'
chk_target 'env -u of another name keeps the target'      DENY  '{"command":"GH_REPO=ghost/x env -u FOO gh pr review 5 --approve"}'
# Every post of a command is checked, the target of an earlier `export` counts, a heredoc text does not hide the
# real call, and a `#` comment holds no command and no option. Any earlier `GH_REPO=` that differs from the checked
# target blocks, a prefix of another command too (fail-closed).
chk_target 'export GH_REPO earlier in the command'        DENY  '{"command":"export GH_REPO=ghost/x; gh pr review 5 --approve"}'
chk_target 'GH_REPO= as the prefix of another command'      DENY  '{"command":"export GH_REPO=ghost/x; GH_REPO=o/r gh pr view 5; gh pr review 5 --approve"}'
chk_target 'export GH_REPO of the line'                   ALLOW '{"command":"export GH_REPO=o/r; gh pr review 5 --approve"}'
chk_target 'export GH_REPO, then env -u (fail-closed)'      DENY  '{"command":"export GH_REPO=ghost/x; env -u GH_REPO gh pr review 5 --approve"}'
chk_target 'two posts, the second for another PR'         DENY  '{"command":"gh pr review 5 -R o/r --approve; gh pr review 6 -R o/r --approve"}'
chk_target 'two posts, both for the PR of the line'       ALLOW '{"command":"gh pr review 5 -R o/r --comment; gh pr review 5 -R o/r --approve"}'
chk_target 'a heredoc text before the real post'          DENY  '{"command":"cat <<EOF\ngh -R o/r pr review 5\nEOF\ngh pr review 6 -R o/r --approve"}'
chk_target 'a comment with -R is no option'               ALLOW '{"command":"gh pr review 5 --approve # -R ghost/x"}'
expect 'a comment that holds a post is no post'          ALLOW \
  "$(rv_verdict "$nr" Bash '{"command":"echo hi # ; gh pr review 5 -R o/r --approve"}' "$gh_url")"
expect 'a # inside a word starts no comment'             DENY  "$(rv_verdict "$nr" Bash '{"command":"echo a#b; gh pr review 5 -R o/r --approve"}' "$gh_url")"
# A heredoc body that only data takes (`cat`, a file) holds no post (lib/heredoc.sh); one an interpreter reads
# (`bash <<EOF`, `| sh`) and one that never ends stay code, so their post for a PR without a line blocks.
chk_target 'a heredoc text after the real post'           ALLOW '{"command":"gh pr review 5 -R o/r --approve; cat <<'"'EOF'"'\ngh pr review 6 -R o/r --approve\nEOF"}'
chk_target 'a body file by heredoc before the post'       ALLOW '{"command":"cat > b.md <<'"'EOF'"'\ngh pr review 6 -R o/r --approve\nEOF\ngh pr review 5 -R o/r --approve --body-file b.md"}'
chk_target 'a <<- heredoc with a tab-indented end'        ALLOW '{"command":"cat <<-EOF\n\tgh pr review 6 -R o/r --approve\n\tEOF\ngh pr review 5 -R o/r --approve"}'
chk_target 'an unquoted heredoc keeps its substitution'   DENY  '{"command":"cat <<EOF\n$(gh pr review 6 -R o/r --approve)\nEOF"}'
# Without lib/heredoc.sh no body is stripped: the post quoted in a heredoc to `cat` counts as a post.
rr_nolib="$fix/rr-nolib"; mkdir -p "$rr_nolib/lib"
cp "$ruleread" "$rr_nolib/"; cp "$hooks/lib/stdin.sh" "$hooks/lib/tempdir.sh" "$hooks/lib/segments.awk" "$rr_nolib/lib/"
ruleread="$rr_nolib/require-rule-read.sh" chk_target 'without lib/heredoc.sh a body counts' DENY '{"command":"gh pr review 5 -R o/r --approve; cat <<'"'EOF'"'\ngh pr review 6 -R o/r --approve\nEOF"}'
# Without lib/segments.awk, or with an awk that fails or is missing, the command cannot be split: the review gate
# passes the call.
rr_noseg="$fix/rr-noseg"; mkdir -p "$rr_noseg/lib"
cp "$ruleread" "$rr_noseg/"; cp "$hooks/lib/stdin.sh" "$hooks/lib/tempdir.sh" "$hooks/lib/heredoc.sh" "$rr_noseg/lib/"
ruleread="$rr_noseg/require-rule-read.sh" chk_target 'without lib/segments.awk the call passes' ALLOW '{"command":"gh pr review 6 -R o/r --approve"}'
awkfail="$fix/awkfail"; mkdir -p "$awkfail"; printf '#!/usr/bin/env bash\nexit 2\n' > "$awkfail/awk"; chmod +x "$awkfail/awk"
# The calls of these cases run with a PATH that holds no awk: pb-hook needs none and answers them by its rules.
export PLAYBOOK_PARITY_SKIP=1
expect 'an awk that fails lets the call pass'             ALLOW "$(RV_PATH="$awkfail" rv_verdict "$nr" Bash '{"command":"gh pr review 6 -R o/r --approve"}' "$gh_url")"
unset PLAYBOOK_PARITY_SKIP
noawk="$fix/noawk"; mkdir -p "$noawk"
# A wrapper per tool, not a link: Git Bash copies an .exe for ln -s, and the copy finds none of its DLLs.
for t in bash jq git cat timeout date tail grep mkdir rm; do
  printf '#!%s\nexec %q "$@"\n' "$(command -v bash)" "$(command -v "$t")" > "$noawk/$t"; chmod +x "$noawk/$t"
done
export PLAYBOOK_PARITY_SKIP=1
expect 'a missing awk lets the review post pass'       0 "$(printf '%s' "$(tool_event "$nr" Bash '{"command":"gh pr review 6 -R o/r --approve"}' "$(next_sid)")" \
  | TMPDIR="$gate_tmp" CLAUDE_PROJECT_DIR="$rv_root" PATH="$noawk" "$noawk/bash" "$ruleread" 2>&1 | grep -c deny || true)"
unset PLAYBOOK_PARITY_SKIP
chk_target 'a heredoc body with an apostrophe'            DENY  '{"command":"cat <<EOF\nit'"'"'s fine\nEOF\ngh pr review 6 -R o/r --approve"}'
chk_target 'a heredoc read by bash holds a post'          DENY  '{"command":"bash <<'"'EOF'"'\ngh pr review 6 -R o/r --approve\nEOF"}'
chk_target 'a heredoc piped to a shell holds a post'      DENY  '{"command":"cat <<EOF | sh\ngh pr review 6 -R o/r --approve\nEOF"}'
chk_target 'a heredoc without a closing line is kept'     DENY  '{"command":"cat <<EOF\ngh pr review 6 -R o/r --approve"}'
chk_target 'a here-string is no heredoc'                  DENY  '{"command":"cat <<<x\ngh pr review 6 -R o/r --approve\nEOF"}'
chk_target '$env:GH_REPO names another repo (PowerShell)'  DENY  '{"command":"$env:GH_REPO = \"ghost/x\"; gh pr review 5 --approve"}'
chk_target '$env:GH_REPO names the repo of the line'       ALLOW '{"command":"$env:GH_REPO = \"o/r\"; gh pr review 5 --approve"}'
chk_target 'GH_REPO with a host names the repo'            ALLOW '{"command":"GH_REPO=github.com/o/r gh pr review 5 --approve"}'
chk_target '-R with a host names the repo'                 ALLOW '{"command":"gh pr review 5 -R github.com/o/r --approve"}'
# gh reads the repo of the folder it runs in: a change of folder before an unnamed post is read, or refused.
rv_other="$fix/rv-other"; mkdir -p "$rv_other"; git -C "$rv_other" init -q; git -C "$rv_other" remote add origin https://github.com/ghost/x.git
rv_same="$fix/rv-same"; mkdir -p "$rv_same"; git -C "$rv_same" init -q; git -C "$rv_same" remote add origin git@github.com:o/r.git
chk_target 'cd into a clone of another repo'               DENY  "{\"command\":\"cd $rv_other && gh pr review 5 --approve\"}"
chk_target 'cd into a clone of the repo of the line'       ALLOW "{\"command\":\"cd $rv_same && gh pr review 5 --approve\"}"
# The origin of a folder is asked once per command, however many posts run in it.
gitlog="$fix/git-calls.log"; gitstub="$fix/gitstub"; mkdir -p "$gitstub"
printf '#!/usr/bin/env bash\n[ "$3" != remote ] || echo x >> "%s"\nexec "%s" "$@"\n' "$gitlog" "$(command -v git)" > "$gitstub/git"
chmod +x "$gitstub/git"; : > "$gitlog"
RV_PATH="$gitstub" rv_verdict "$fix/review-head-a.jsonl" Bash "{\"command\":\"cd $rv_same && gh pr review 5 --comment; gh pr review 5 --approve\"}" "$gh_url" "" "$rv_git" >/dev/null
expect 'one origin lookup for two posts in one folder'     1     "$(wc -l < "$gitlog" | tr -d ' ')"
chk_target 'cd into a folder that is no clone'             DENY  '{"command":"cd / && gh pr review 5 --approve"}'
check_contains 'the denial names the way out'              '-R <owner>/<repo>' "$(cat "$rv_last")"
chk_target 'cd to a variable'                              DENY  '{"command":"cd \"$d\" && gh pr review 5 --approve"}'
chk_target 'cd, but the post names its repo'               ALLOW "{\"command\":\"cd $rv_other && gh pr review 5 -R o/r --approve\"}"
chk_target 'cd in a subshell that ended'                   ALLOW "{\"command\":\"(cd $rv_other); gh pr review 5 --approve\"}"
chk_target 'cd before an api post to {owner}/{repo}'       DENY  "{\"command\":\"cd $rv_other && gh api repos/{owner}/{repo}/pulls/5/reviews -f event=APPROVE\"}"
chk_target 'Set-Location into the repo of the line'        ALLOW "{\"command\":\"Set-Location $rv_same; gh pr review 5 --approve\"}"
chk_target 'export GH_REPO inside a quoted text'          ALLOW '{"command":"echo \"export GH_REPO=ghost/x\"; gh pr review 5 --approve"}'
chk_target 'export GH_REPO in a subshell that ended'      ALLOW '{"command":"(export GH_REPO=ghost/x); gh pr review 5 --approve"}'
chk_target 'export GH_REPO in the same subshell'          DENY  '{"command":"(export GH_REPO=ghost/x; gh pr review 5 --approve)"}'
# A `#` starts a comment only behind an unescaped blank and outside `${...}`; a quote in a comment hides nothing.
chk_target 'an escaped blank before # is no comment'      DENY  '{"command":"echo \\ #; gh pr review 6 -R o/r --approve"}'
chk_target 'a # inside ${...} is no comment'              DENY  '{"command":"echo ${v:- #}; gh pr review 6 -R o/r --approve"}'
chk_target 'an apostrophe in a comment hides nothing'     DENY  '{"command":"echo hi # don'"'"'t\ngh pr review 6 -R o/r --approve\n# it'"'"'s"}'
chk_target 'a comment with an apostrophe after the post'  ALLOW '{"command":"gh pr review 5 -R o/r --approve # don'"'"'t worry"}'
chk_target 'a comment after a quoted span'                ALLOW '{"command":"echo \"x\" # ; gh pr review 6 -R o/r --approve"}'
# Without awk only the review gate passes: `gh pr create` in the same call still owes pr.md.
pr_root="$fix/pr-root"; mkdir -p "$pr_root/.agents/rules"; printf -- '---\ntrigger: pr\n---\n' > "$pr_root/.agents/rules/pr.md"
cr_root="$fix/cr-root"; mkdir -p "$cr_root/.agents/rules"; printf -- '---\ntrigger: carrier\n---\n' > "$cr_root/.agents/rules/carrier.md"
export PLAYBOOK_PARITY_SKIP=1
expect 'a missing awk keeps the carrier gate'            1     "$(printf '%s' "$(tool_event "$nr" Bash '{"command":"gh issue create -t x -b y; gh api user"}' "$(next_sid)")" \
  | TMPDIR="$gate_tmp" CLAUDE_PROJECT_DIR="$cr_root" PATH="$noawk" "$noawk/bash" "$ruleread" 2>&1 | grep -c '.agents/rules/carrier.md' || true)"
expect 'a missing awk keeps the pr gate'                  1     "$(printf '%s' "$(tool_event "$nr" Bash '{"command":"gh pr create -t x -b y; gh api repos/o/r/pulls/5/comments"}' "$(next_sid)")" \
  | TMPDIR="$gate_tmp" CLAUDE_PROJECT_DIR="$pr_root" PATH="$noawk" "$noawk/bash" "$ruleread" 2>&1 | grep -c '.agents/rules/pr.md' || true)"
unset PLAYBOOK_PARITY_SKIP
deep="gh pr review 5 -R o/r --approve"; for _ in $(seq 1 20); do deep="eval $deep"; done
expect 'a post nested too deep is read fail-closed'       DENY  "$(dm "$deep" "$all_read")"
check_contains 'the denial names the nesting'              'nested more than 16 levels' "$(cat "$rv_last")"
# The endpoint of a call comes from a substitution: the commands inside it count for the call (fail-closed).
expect 'an endpoint only from $(...)'                     DENY  "$(dm "gh api \$(echo $rv5) -f event=APPROVE")"
expect 'a review id from $(...)'                          DENY  "$(dm "gh api $rv5/\$(cat id)/events -f event=APPROVE")"
expect 'PowerShell $r=gh pr review'                       DENY  "$(dm '$r=gh pr review 5 -R o/r --approve' '' PowerShell)"
# gh pr create in a quoted text is no command; at a command position it owes pr.md.
expect 'gh pr create in a quoted text owes nothing'       ALLOW "$(dm 'git commit -m "gh pr create"')"
expect 'gh pr create at a command position owes pr.md'    DENY  "$(dm 'echo x && gh pr create -t a -b b')"
# Flags and value options before the endpoint, long field forms, a query string, redirections: each still a post.
for pre in '--silent' '--paginate' '-i' '-q .id' '--jq .id' '--header X:1' '2>e' '< in' '0< in' '&>o'; do
  expect "post: $pre before the endpoint"                 DENY  "$(dm "gh api $pre $rv5 -f event=APPROVE")"
done
expect 'post: --field event=APPROVE'                      DENY  "$(dm "gh api $rv5 --field event=APPROVE")"
expect 'post: --raw-field=body=x'                         DENY  "$(dm "gh api $rv5 --raw-field=body=x")"
check_not_contains 'a named body field gets no read hint'  '--method GET' "$(cat "$rv_last")"
expect 'post: a query string on the endpoint'             DENY  "$(dm "gh api $rv5?x=1 -f event=APPROVE")"
# A call with a substitution reads on only up to the next gh api: that call's field is its own.
expect 'read: a substitution, then another gh api'        ALLOW "$(dm "gh api -H \"\$(cat h)\" $rv5 --jq .; gh api -f x=1 repos/o/r/issues/5/comments")"
# A substitution for the start of the path still names a review endpoint (fail-closed).
expect 'post: "$(...)/reviews" as the endpoint'          DENY  "$(dm "gh api \"\$(echo repos/o/r/pulls/5)/reviews\" -f event=APPROVE")"
expect 'read: "$(...)/reviews" with GET'                 ALLOW "$(dm "gh api --method GET \"\$(echo repos/o/r/pulls/5)/reviews\"")"
# A call without a substitution reads none of the records before it.
expect 'read: a call after another, no substitution'      ALLOW "$(dm "gh api $rv5 --jq .[].id; gh api -f x=\"\$(date)\" repos/o/r/issues/5/comments")"
expect 'a CR between the words is a blank'                DENY  "$(dm "gh pr${cr}review 5 -R o/r --approve")"
# GH_REPO for {owner}/{repo}: in scope or as the call's prefix, the last one is the target - before the folder.
expect '{owner}/{repo}: GH_REPO beats the folder'         ALLOW "$(rv_verdict "$fix/review-head-a.jsonl" Bash "{\"command\":\"export GH_REPO=o/r; cd $rv_other; gh api repos/{owner}/{repo}/pulls/5/reviews -f event=APPROVE\"}" "$gh_url" "" "$rv_git")"
: > "$gh_log"
expect '{owner}/{repo} with GH_REPO in scope'             ALLOW "$(rv_verdict "$fix/review-head-a.jsonl" Bash '{"command":"export GH_REPO=o/r; gh api repos/{owner}/{repo}/pulls/5/reviews -f event=APPROVE"}' "$gh_url" "" "$rv_git" "" "$gh_log")"
expect '{owner}/{repo}: gh is asked for the GH_REPO'      'api repos/o/r/pulls/5 --jq .head.sha' "$(head -n1 "$gh_log")"
expect '{owner}/{repo} with another GH_REPO in scope'     DENY  "$(rv_verdict "$fix/review-head-a.jsonl" Bash '{"command":"export GH_REPO=o/x; gh api repos/{owner}/{repo}/pulls/5/reviews -f event=APPROVE"}' "$gh_url" "" "$rv_git")"
expect 'a glued $env:GH_REPO="o/r" (PowerShell)'          ALLOW "$(rv_verdict "$fix/review-head-a.jsonl" PowerShell '{"command":"$env:GH_REPO=\"o/r\"; gh pr review 5 --approve"}' "$gh_url" "" "$rv_git")"
expect 'a backtick does not leak GH_REPO'                 ALLOW "$(rv_verdict "$fix/review-head-a.jsonl" Bash '{"command":"echo `export GH_REPO=ghost/x`; gh pr review 5 --approve"}' "$gh_url" "" "$rv_git")"
# A body flag's value is no PR number, wherever it stands.
for b in '-b 3' '--body 3' '-F 3' '--body-file 3'; do
  expect "a body flag $b before the PR number"             'api repos/o/r/pulls/5 --jq .head.sha' \
    "$(gh_args "{\"command\":\"gh pr review $b 5 -R o/r --approve\"}")"
done
expect 'a URL with a path after the number'              'api repos/o/r/pulls/5 --jq .head.sha' \
  "$(gh_args '{"command":"gh pr review https://github.com/o/r/pull/5/files --approve"}')"
chk_target 'env --unset GH_REPO clears the target'        ALLOW '{"command":"GH_REPO=ghost/x env --unset GH_REPO gh pr review 5 --approve"}'
chk_target 'env -uGH_REPO clears the target'              ALLOW '{"command":"GH_REPO=ghost/x env -uGH_REPO gh pr review 5 --approve"}'
# The words of an earlier command's -c code are no substitution of a later call.
expect 'read: -c code before a call with a substitution'  ALLOW \
  "$(dm "bash -c \"echo $rv5\"; gh api user -f a=\$(date) --jq .x # /reviews")"
# Code nested too deep still owes the rule of the gh command it holds.
deep="gh pr create -t a -b b"; for _ in $(seq 1 18); do deep="eval $deep"; done
expect 'gh pr create nested too deep owes pr.md'          DENY  "$(dm "$deep" 'review evidence skill-pr-poll-review-gates skill-pr-poll-review-checks')"
check_contains 'that denial names pr.md'                   '.agents/rules/pr.md' "$(cat "$rv_last")"
expect 'watch -n 5 gh pr review'                          DENY  "$(dm 'watch -n 5 gh pr review 5 -R o/r --approve')"
# Where the segmenter (lib/segments.awk) reads a command as the shell does.
expect 'a quoted text with a substitution holds no post'  ALLOW "$(rv_verdict "$nr" Bash '{"command":"echo \"gh pr review 5 -R o/r $(date)\""}' "$gh_url")"
expect 'a -c of a program that is no shell holds no code' ALLOW "$(rv_verdict "$nr" Bash '{"command":"git -c \"gh pr review 5 -R o/r\" status"}' "$gh_url")"
expect 'a # right after ; starts a comment'               ALLOW "$(rv_verdict "$nr" Bash '{"command":"echo a;#; gh pr review 6 -R o/r --approve"}' "$gh_url")"
expect 'the verb right before a ; is the post'            DENY  "$(rv_verdict "$nr" Bash '{"command":"echo 5 | xargs gh pr review; echo done"}' "$gh_url")"
chk_target 'a cd that is an argument changes no folder'   ALLOW '{"command":"echo cd /; gh pr review 5 --approve"}'
expect 'several spaces: the PR is still read'            'api repos/o/r/pulls/5 --jq .head.sha' \
  "$(gh_args '{"command":"gh   pr  review 5 -R o/r --approve"}')"

finish
