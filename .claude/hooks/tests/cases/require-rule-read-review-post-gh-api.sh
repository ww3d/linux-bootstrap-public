#!/usr/bin/env bash
# Hook suite section: require-rule-read.sh, the review post through gh api, REST and graphql
# Run alone: bash .claude/hooks/tests/cases/require-rule-read-review-post-gh-api.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../require-rule-read-review-post-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../require-rule-read-review-post-setup.sh"

# The setup's clone with the ssh spelling of its origin.
git -C "$rv_git" remote set-url origin git@github.com:o/r.git

echo "== require-rule-read.sh: gh api reads only its own words and its method as gh does (ww3d/playbook#544) =="
# The measured probes: reads stay free, whatever follows the call behind a separator.
expect 'read: a grep -F behind a pipe is no field'          ALLOW "$(dm "gh api $rv5 --paginate --jq '.[].body' | grep -F Verdict")"
expect 'read: plain GET'                                    ALLOW "$(dm "gh api $rv5")"
expect 'read: --jq with a pipe inside the filter'           ALLOW "$(dm "gh api $rv5 --jq '.[] | .state'")"
expect 'read: -q'                                           ALLOW "$(dm "gh api $rv5 -q '.[].id'")"
expect 'read: piped to jq'                                  ALLOW "$(dm "gh api $rv5 | jq .")"
expect 'read: piped to Select-String (PowerShell)'          ALLOW "$(dm "gh api $rv5 | Select-String Verdict" '' PowerShell)"
expect 'read: gh pr view --json reviews'                    ALLOW "$(dm 'gh pr view 5 --json reviews')"
expect 'read: a -f of the next command after ;'             ALLOW "$(dm "gh api $rv5; grep -f pat out.txt")"
expect 'read: a -f of the next command after &&'            ALLOW "$(dm "gh api $rv5 && echo -f")"
expect 'read: --method=GET with a query field'              ALLOW "$(dm "gh api --method=GET $rv5 -f per_page=1")"
expect 'free: -X DELETE of a pending review'                ALLOW "$(dm "gh api -X DELETE $rv5/77")"
expect 'free: a quoted text that names a post'              ALLOW "$(dm "git commit -m \"gh api $rv5 -f event=APPROVE\"")"
expect 'free: a heredoc that writes a probe script'         ALLOW "$(dm "cat > p.sh <<'EOF'"$'\n'"gh api $rv5 -f event=APPROVE"$'\n'"EOF")"
# Writes: a field without a method is a POST, as gh sends it, and the denial names the way to read.
expect 'post: -F per_page=100 without a method'             DENY  "$(dm "gh api $rv5 -F per_page=100")"
check_contains 'the denial names --method GET'              '--method GET' "$(cat "$rv_last")"
expect 'post: a field behind a redirection'                 DENY  "$(dm "gh api $rv5 2>&1 -f event=APPROVE")"
expect 'post: -XPUT edits the text of a review'             DENY  "$(dm "gh api -XPUT $rv5/77 -f body=x")"
check_not_contains 'an explicit method gets no read hint'   '--method GET' "$(cat "$rv_last")"
expect 'post: a heredoc read by bash holds one'             DENY  "$(dm "bash <<'EOF'"$'\n'"gh api $rv5 -f event=APPROVE"$'\n'"EOF")"
expect 'post: denied until the review refs are read'      DENY  "$(dm "gh api $rv5 -f event=APPROVE" 'pr review evidence')"
check_contains 'the post owes gates.md'                     'pr-poll-review/reference/gates.md' "$(cat "$rv_last")"
# Words that join or hide a call: a continued line, an escaped separator, a group, a redirection before the endpoint.
nl=$'\n'
expect 'post: a backslash-newline continues the call'      DENY  "$(dm "gh api $rv5 \\${nl}  -f event=APPROVE")"
expect 'post: flags first, continued over three lines'     DENY  "$(dm "gh api \\${nl}  -X POST \\${nl}  $rv5 \\${nl}  -f event=APPROVE")"
expect 'read: the next line is another command'            ALLOW "$(dm "gh api $rv5${nl}grep -f pat out.txt")"
expect 'post: a backtick continues it in PowerShell'       DENY  "$(dm "gh api \`${nl}  -X POST \`${nl}  $rv5 \`${nl}  -f event=APPROVE" '' PowerShell)"
expect 'post: a $(...) field before the endpoint'          DENY  "$(dm "gh api -f event=APPROVE -f body=\"\$(cat b.md)\" $rv5")"
expect 'post: an --input <(...) before the endpoint'       DENY  "$(dm "gh api --input <(jq -n '{}') $rv5")"
expect 'post: an escaped ; in a field value'               DENY  "$(dm "gh api -f body=a\\;b -f event=APPROVE $rv5")"
expect 'post: a redirection before the endpoint'           DENY  "$(dm "gh api > out.json -X POST $rv5 -f event=APPROVE")"
expect 'post: &> is no separator'                          DENY  "$(dm "gh api $rv5 &>/dev/null -f event=APPROVE")"
expect 'post: <& is no separator'                          DENY  "$(dm "gh api $rv5 <&0 -f event=APPROVE")"
# A substitution in the call may hold quotes and brackets the masking cannot follow: the call is then read up to the
# next `gh api`, its first review endpoint counted (fail-closed).
expect 'post: a $(cat "$f") field before the endpoint'     DENY  "$(dm "gh api -f body=\"\$(cat \"\$f\")\" -f event=APPROVE $rv5")"
expect 'post: a heredoc body with 1) before the endpoint'  DENY  "$(dm "gh api -X POST -f event=APPROVE -f body=\"\$(cat <<'EOF'${nl}Two points:${nl}1) naming${nl}EOF${nl})\" $rv5")"
expect 'post: a ) quoted inside the substitution'          DENY  "$(dm "gh api -f body=\"\$(echo ')')\" $rv5")"
expect 'post: a backtick substitution before the endpoint' DENY  "$(dm "gh api -f body=\`cat b.md\` $rv5")"
expect 'post: a nested group before the endpoint'          DENY  "$(dm "gh api -f n=\$(( (1+2) * 3 )) $rv5")"
expect 'post: $(Get-Content) before the endpoint (PowerShell)' DENY "$(dm "gh api -X POST -f \"body=\$(Get-Content \"b.md\" -Raw)\" $rv5" '' PowerShell)"
expect 'dismissal: a $(cat "$m") message, controller.md not read'  DENY  "$(dm "gh api -X PUT -f message=\"\$(cat \"\$m\")\" $rv5/9/dismissals")"
check_contains 'that denial names controller.md'                   '.agents/rules/controller.md' "$(cat "$rv_last")"
expect 'read: a $(...) filter before the endpoint'         ALLOW "$(dm "gh api --jq \"\$(cat q.jq)\" $rv5")"
expect 'read: a substitution, then a field of the next command (over-block)' DENY "$(dm "gh api -H \"\$(cat h)\" $rv5; grep -f x y")"
expect 'post: a CRLF continuation'                         DENY  "$(dm "gh api $rv5 \\${cr}${nl}  -f event=APPROVE")"
expect 'dismissal continued over lines, controller.md not read'    DENY  "$(dm "gh api \\${nl}  -X PUT $rv5/9/dismissals -f message=x")"
check_contains 'the continued dismissal names controller.md'       '.agents/rules/controller.md' "$(cat "$rv_last")"
expect 'post: REST through gh.exe'                         DENY  "$(dm "gh.exe api $rv5 -f event=APPROVE")"
expect 'post: >| before the endpoint'                      DENY  "$(dm "gh api >| out -X POST $rv5")"
expect 'post: *> before the endpoint (PowerShell)'         DENY  "$(dm "gh api *> \$null -X POST $rv5" '' PowerShell)"
expect 'post: an event field gets no read hint'            DENY  "$(dm "gh api $rv5 -f event=APPROVE")"
check_not_contains 'a named post field gets no read hint'  '--method GET' "$(cat "$rv_last")"
# lib/heredoc.sh: an operator inside quotes or a comment is none; an assignment before the heredoc runs nothing.
expect 'a quoted <<EOF opens no heredoc'                   DENY  "$(dm "echo '<<EOF'${nl}gh api $rv5 -f event=APPROVE${nl}EOF")"
expect 'a <<EOF in a comment opens no heredoc'             DENY \
  "$(dm "echo hi # <<EOF${nl}gh api $rv5 -f event=APPROVE${nl}EOF")"
expect 'an assignment before a heredoc to cat'             ALLOW "$(dm "n=1; cat >> m.sh <<'EOF'${nl}gh api $rv5 -f event=APPROVE${nl}EOF")"
expect 'a quoted assignment before a heredoc to cat'       ALLOW "$(dm "x=\"a\"; cat >> m.sh <<'EOF'${nl}gh api $rv5 -f event=APPROVE${nl}EOF")"
expect 'an unlisted command before the heredoc keeps it'   DENY  "$(dm "head a > m.sh; cat >> m.sh <<'EOF'${nl}gh api $rv5 -f event=APPROVE${nl}EOF")"
# A gh called by a quoted path, PowerShell's $env:GH_REPO, a host before the repo, and a change of folder.
expect 'post through a quoted gh.exe path (PowerShell)'    DENY  "$(dm "& 'C:/Program Files/GitHub CLI/gh.exe' api $rv5 -f event=APPROVE" '' PowerShell)"
expect 'graphql through a quoted gh.exe path'              DENY  "$(dm "& \"C:\\Program Files\\GitHub CLI\\gh.exe\" api graphql -f query='mutation { submitPullRequestReview(input: {}) { clientMutationId } }'" "$all_read" PowerShell)"
expect 'gh pr review through a quoted path'                DENY  "$(dm "& 'C:/Program Files/GitHub CLI/gh.exe' pr review 5 -R o/r --approve" '' PowerShell)"
expect 'a quoted path that names gh is no call'            ALLOW "$(dm "echo 'C:/tools/gh' api $rv5 -f event=APPROVE")"
# A command starts after a keyword, a case label, a PowerShell assignment and inside iex, too.
expect 'post after if'                                     DENY  "$(dm "if gh api $rv5 -f event=APPROVE; then echo ok; fi")"
expect 'post after elif'                                   DENY  "$(dm "if false; then :; elif gh api $rv5 -f event=APPROVE; then :; fi")"
expect 'post after while'                                  DENY  "$(dm "while gh api $rv5 -f event=APPROVE; do break; done")"
expect 'post after until'                                  DENY  "$(dm "until gh api $rv5 -f event=APPROVE; do break; done")"
expect 'post after a case label'                           DENY  "$(dm "case x in x) gh api $rv5 -f event=APPROVE;; esac")"
expect 'post after $null = (PowerShell)'                   DENY  "$(dm "\$null = gh api $rv5 -f event=APPROVE" '' PowerShell)"
expect 'post inside iex (PowerShell)'                      DENY  "$(dm "iex 'gh api $rv5 -f event=APPROVE'" '' PowerShell)"
expect 'post inside Invoke-Expression (PowerShell)'        DENY  "$(dm "Invoke-Expression \"gh api $rv5 -f event=APPROVE\"" '' PowerShell)"
expect 'gh pr review after if'                             DENY  "$(dm "if gh pr review 5 -R o/r --approve; then :; fi")"
# Short flags bundled behind gh's boolean -i count as the last one.
expect 'post: -iX POST'                                    DENY  "$(dm "gh api -iX POST $rv5 -f event=APPROVE")"
expect 'post: -iXPOST'                                     DENY  "$(dm "gh api -iXPOST $rv5 --input r.json")"
expect 'post: -if event=APPROVE'                           DENY  "$(dm "gh api $rv5 -if event=APPROVE")"
expect 'post: -iFevent=APPROVE'                            DENY  "$(dm "gh api $rv5 -iFevent=APPROVE")"
expect 'post: -iH before the endpoint'                     DENY  "$(dm "gh api -iH x $rv5 -f event=APPROVE")"
expect 'read: -i alone'                                    ALLOW "$(dm "gh api -i $rv5")"
# A value flag's word is no endpoint.
for vf in -t --template -p --preview --cache; do
  expect "post: $vf before the endpoint"                   DENY  "$(dm "gh api $vf x $rv5 -f event=APPROVE")"
done
# A literal <<EOF inside "..." with a substitution opens no heredoc; one inside the substitution does.
expect 'a <<EOF in "...$(...)" opens no heredoc'          DENY  "$(dm "echo \"x <<EOF \$(pwd)\"${nl}gh pr review 5 -R o/r --approve${nl}EOF")"
# A quoted delimiter drops the body; an unquoted one keeps its substitutions as code.
expect 'a quoted heredoc drops its substitution'           ALLOW "$(dm "cat <<'EOF'${nl}\$(gh api $rv5 -f event=APPROVE)${nl}EOF")"
expect 'an unquoted heredoc keeps its substitution (api)'  DENY  "$(dm "cat <<EOF${nl}\$(gh api $rv5 -f event=APPROVE)${nl}EOF")"
# A call longer than the window is read as a post whose PR is unknown, and the denial names the way out.
long_body="$(head -c 8300 /dev/zero | tr '\0' x)"
expect 'post: an 8 KB field before the endpoint'           DENY  "$(dm "gh api -X POST -f body='$long_body' -f event=APPROVE $rv5")"
check_contains 'the denial names a body file'              'body=@file' "$(cat "$rv_last")"
expect 'read: an 8 KB call that names no review'           ALLOW "$(dm "gh api -X POST -f body='$long_body' repos/o/r/issues/5/comments")"
# A match that crosses 4 KB of text is found whole.
pad="$(head -c 3500 /dev/zero | tr '\0' x)"; val="$(head -c 700 /dev/zero | tr '\0' y)"
expect 'a post behind 3.5 KB with a 700-byte prefix'       DENY  "$(dm "echo $pad; BODY=$val gh pr review 5 -R o/r --approve")"
# A PR or review id given as a variable takes the path of an unknown PR.
expect 'post to pulls/$PR/reviews'                         DENY  "$(dm "gh api repos/o/r/pulls/\$PR/reviews -f event=APPROVE")"
expect 'post to pulls/${PR}/reviews, a skill line'         WARN  "$(dm "gh api repos/o/r/pulls/\${PR}/reviews -f event=APPROVE" "$all_read" Bash "$fix/review-head-a.jsonl")"
expect 'dismissal of reviews/$ID, controller.md not read'          DENY  "$(dm "gh api -X PUT repos/o/r/pulls/5/reviews/\$ID/dismissals -f message=x")"
check_contains 'the variable dismissal names controller.md'        '.agents/rules/controller.md' "$(cat "$rv_last")"
# Each flag form gh reads, flags before the endpoint included.
expect 'post: a field before the endpoint'                 DENY  "$(dm "gh api -f event=APPROVE $rv5")"
expect 'post: a header before the endpoint'                DENY  "$(dm "gh api -H 'Accept: application/vnd.github+json' $rv5 -f event=APPROVE")"
expect 'post: --hostname before the endpoint'              DENY  "$(dm "gh api --hostname github.com $rv5 -f event=APPROVE")"
expect 'read: -q before the endpoint'                      ALLOW "$(dm "gh api -q .id $rv5")"
expect 'post: an attached -fevent=APPROVE'                 DENY  "$(dm "gh api $rv5 -fevent=APPROVE")"
expect 'post: --field='                                    DENY  "$(dm "gh api $rv5 --field=event=APPROVE")"
expect 'post: --raw-field'                                 DENY  "$(dm "gh api $rv5 --raw-field body=x")"
expect 'post: --input without a method'                    DENY  "$(dm "gh api $rv5 --input r.json")"
expect 'post: --input='                                    DENY  "$(dm "gh api $rv5 --input=r.json")"
expect 'read: -XGET with a query field'                    ALLOW "$(dm "gh api -XGET $rv5 -f per_page=1")"
expect 'post: -XPOST to the reviews'                       DENY  "$(dm "gh api -XPOST $rv5 -f event=APPROVE")"
check_not_contains 'an explicit POST gets no read hint'    '--method GET' "$(cat "$rv_last")"
expect 'read: -X get in lower case'                        ALLOW "$(dm "gh api -X get $rv5 -f per_page=1")"
expect 'post: -X post in lower case'                       DENY  "$(dm "gh api -X post $rv5 --input r.json")"
expect 'read: -X HEAD'                                     ALLOW "$(dm "gh api -X HEAD $rv5 -f per_page=1")"
expect 'post: a quoted endpoint'                           DENY  "$(dm "gh api \"$rv5\" -f event=APPROVE")"
expect 'post: a quoted method'                             DENY  "$(dm "gh api -X \"POST\" $rv5 --input r.json")"
# Every api post of a command is checked against the skill's lines, like every `gh pr review`.
expect 'two api posts, the second for a PR without a line' DENY  "$(dm "gh api $rv5 -f event=COMMENT; gh api repos/o/r/pulls/6/reviews -f event=APPROVE" "$all_read" Bash "$fix/review-head-a.jsonl")"
check_contains 'the denial names the PR without a line'    'o/r#6' "$(cat "$rv_last")"
expect 'gh pr review and an api post for another PR'       DENY  "$(dm "gh pr review 5 -R o/r --approve; gh api repos/o/r/pulls/6/reviews -f event=APPROVE" "$all_read" Bash "$fix/review-head-a.jsonl")"
check_contains 'the mixed denial names the api PR'         'o/r#6' "$(cat "$rv_last")"
expect 'two api posts for the PR of the line'              ALLOW "$(dm "gh api $rv5 -f event=COMMENT; gh api $rv5 -f event=APPROVE" "$all_read" Bash "$fix/review-head-a.jsonl")"
# A dismissal owes controller.md alone: no review rule, no skill reference, no '/pr-poll-review' run.
dismiss="gh api -X PUT $rv5/123/dismissals -f message=superseded"
expect 'dismissal: controller.md read'                              ALLOW "$(dm "$dismiss" controller)"
expect 'dismissal: controller.md not read'                          DENY  "$(dm "$dismiss")"
check_contains 'the denial names controller.md'                     '.agents/rules/controller.md' "$(cat "$rv_last")"
check_contains 'the denial names controller-mode Schritt 5'    'controller-mode/SKILL.md, Schritt 5' "$(cat "$rv_last")"
check_not_contains 'the denial does not ask for review.md'  'review.md' "$(cat "$rv_last")"
check_not_contains 'the denial does not ask for pr.md'      '.agents/rules/pr.md' "$(cat "$rv_last")"
expect 'dismissal: pr.md read alone does not pass (REQ-308)' DENY  "$(dm "$dismiss" pr)"
expect 'dismissal: --method PUT, controller.md read'                ALLOW "$(dm "gh api --method PUT $rv5/123/dismissals -f message=x" controller)"
expect 'dismissal: --method PUT, controller.md not read'            DENY  "$(dm "gh api --method PUT $rv5/123/dismissals -f message=x")"
check_contains 'the --method PUT denial names controller.md'        '.agents/rules/controller.md' "$(cat "$rv_last")"
expect 'a post next to a dismissal still owes the review'   DENY  "$(dm "$dismiss; gh api $rv5 -f event=APPROVE" controller)"
# The placeholders gh fills from the checkout name no repo: the origin remote is the target.
: > "$gh_log"
expect 'post to {owner}/{repo}: the origin repo'            ALLOW "$(rv_verdict "$fix/review-head-a.jsonl" Bash '{"command":"gh api repos/{owner}/{repo}/pulls/5/reviews -f event=APPROVE"}' "$gh_url" "" "$rv_git" "" "$gh_log")"
expect 'post to {owner}/{repo}: gh is asked for o/r'        'api repos/o/r/pulls/5 --jq .head.sha' "$(head -n1 "$gh_log")"
expect 'post to {owner}/{repo} with GH_REPO of another repo' DENY "$(rv_verdict "$fix/review-head-a.jsonl" Bash '{"command":"GH_REPO=ghost/x gh api repos/{owner}/{repo}/pulls/5/reviews -f event=APPROVE"}' "$gh_url" "" "$rv_git")"
expect 'post to {owner}/{repo} with GH_REPO of the line'    ALLOW "$(rv_verdict "$fix/review-head-a.jsonl" Bash '{"command":"GH_REPO=o/r gh api repos/{owner}/{repo}/pulls/5/reviews -f event=APPROVE"}' "$gh_url" "" "$rv_git")"

echo "== require-rule-read.sh: review mutations through gh api graphql (ww3d/playbook#544) =="
gql() { printf 'gh api graphql -f query='"'"'mutation { %s(input: {pullRequestId: "PR_1"}) { clientMutationId } }'"'" "$1"; }
for mut in addPullRequestReview submitPullRequestReview updatePullRequestReview; do
  expect "graphql $mut: no skill run"                      DENY  "$(dm "$(gql "$mut")" "$all_read")"
  check_contains "graphql $mut: the denial asks for the run" "no '/pr-poll-review' ran" "$(cat "$rv_last")"
done
expect 'graphql post: the references are owed'              DENY  "$(dm "$(gql addPullRequestReview)" 'review evidence')"
expect 'graphql post with a skill line: the PR is unknown'  WARN  "$(dm "$(gql addPullRequestReview)" "$all_read" Bash "$fix/review-head-a.jsonl")"
check_contains 'the warning says the head was not compared' 'GraphQL post names node ids only' "$(cat "$rv_last")"
expect 'graphql dismissPullRequestReview: controller.md read'       ALLOW "$(dm "$(gql dismissPullRequestReview)" controller)"
expect 'graphql dismissPullRequestReview: controller.md not read'   DENY  "$(dm "$(gql dismissPullRequestReview)")"
check_contains 'graphql dismissal names controller-mode'    'controller-mode/SKILL.md, Schritt 5' "$(cat "$rv_last")"
for mut in deletePullRequestReview addPullRequestReviewComment addPullRequestReviewThread; do
  expect "graphql $mut is free"                            ALLOW "$(dm "$(gql "$mut")")"
done
expect 'graphql query without a mutation is free'           ALLOW "$(dm "gh api graphql -f query='query { repository(owner: \"o\", name: \"r\") { pullRequest(number: 5) { reviews(first: 5) { nodes { state } } } } }'")"
expect 'graphql mutation in a heredoc fed to gh'            DENY  "$(dm "gh api graphql --input - <<'EOF'"$'\n''{"query": "mutation { addPullRequestReview(input: {}) { clientMutationId } }"}'$'\n'"EOF" "$all_read")"
expect 'a mutation word in a heredoc to cat, no call'       ALLOW "$(dm "cat > q.graphql <<'EOF'"$'\n'"mutation { submitPullRequestReview(input: {}) { clientMutationId } }"$'\n'"EOF")"
expect 'graphql through gh.exe'                             DENY  "$(dm "gh.exe api graphql -f query='mutation { submitPullRequestReview(input: {}) { clientMutationId } }'" "$all_read")"
expect 'graphql with two blanks before api'                DENY  "$(dm "gh  api graphql -f query='mutation { addPullRequestReview(input: {}) { clientMutationId } }'" "$all_read")"
expect 'graphql by its full URL'                           DENY  "$(dm "gh api https://api.github.com/graphql -f query='mutation { addPullRequestReview(input: {}) { clientMutationId } }'" "$all_read")"
# Wanted over-block: once a `gh api graphql` call stands, the mutation word counts anywhere in the command text.
expect 'a mutation word beside a graphql query (over-block)' DENY "$(dm "gh api graphql -f query='query { viewer { login } }'; echo submitPullRequestReview" "$all_read")"
expect 'a mutation word with gh api elsewhere, not graphql' ALLOW "$(dm "gh api $rv5 --jq . # submitPullRequestReview")"

finish
