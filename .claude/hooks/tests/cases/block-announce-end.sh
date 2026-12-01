#!/usr/bin/env bash
# Hook suite section: block-announce-end.sh, a turn never ends on an announcement
# Run alone: bash .claude/hooks/tests/cases/block-announce-end.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../block-announce-end-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../block-announce-end-setup.sh"

echo "== block-announce-end.sh: a turn never ends on an announcement without the act (ww3d/playbook#502) =="
# A sentence about a third person blocks: its free rule is deferred (ww3d/playbook#515), the
# *-deferred cases hold that.
while IFS='|' read -r want name text; do
  ba_text "$name" "$text"
  expect "announce: $name" "$want" "$(ba_run "$ba_dir/$name.jsonl")"
done <<'CASES'
BLOCK|de-next|Fertig. Als Naechstes baue ich die Tests.
BLOCK|de-next-umlaut|Als nächstes prüfe ich den Lauf.
BLOCK|de-ich-werde|Ich werde den PR gleich oeffnen.
BLOCK|de-werde-ich|Danach werde ich die Welle starten.
BLOCK|de-verb-adverb|Ich pruefe jetzt den Lauf.
BLOCK|de-adverb-verb|Danach starte ich den Review.
BLOCK|en-ill|I'll push it now.
BLOCK|en-ill-typographic|I’ll push it now.
BLOCK|en-let-me|Let me check the run.
BLOCK|en-going-to|I'm going to fix the test.
ALLOW|de-sobald|Ich werde mergen, sobald der Lauf gruen ist.
ALLOW|de-wenn|Als Naechstes baue ich die Doku, wenn der Review steht.
ALLOW|en-once|Once CI is green, I'll merge.
ALLOW|question|Soll ich als Naechstes die Tests bauen?
ALLOW|hand-back|#500 Head 5dce7e7 bereit.
ALLOW|past-tense|Ich habe den Lauf geprueft und die Tests gebaut.
BLOCK|de-first-person-act|Ich pruefe den Lauf in der Regel vor dem Push.
BLOCK|de-adverb-first|Jetzt pruefe ich den Lauf.
BLOCK|de-follows|Bericht folgt.
ALLOW|de-report-head|Jetzt geprueft: alle drei Controller haben sie erhalten.
BLOCK|de-dann-wird|Dann wird das Muster angepasst und gegen alle Saetze neu gemessen.
BLOCK|de-danach-kommt|Danach kommt sofort der naechste Punkt.
ALLOW|de-ligature-no-letter|Ich ﬁnde das gleich.
ALLOW|de-waits|Als Naechstes warte ich auf die Freigabe.
ALLOW|de-negation|Ich werde das nicht tun.
ALLOW|de-report|Ich habe den Lauf jetzt neu gestartet.
ALLOW|de-wait-then|Ich warte auf X; danach starte ich Y.
ALLOW|de-wait-sentence-then|Der Lauf laeuft noch. Danach pruefe ich das Ergebnis.
ALLOW|de-wait-earlier|Ich warte auf X. Der PR steht. Danach starte ich Y.
BLOCK|de-then-no-wait|Der PR steht. Danach starte ich Y.
BLOCK|de-third-person-deferred|Danach holt der Dev main herein.
BLOCK|de-third-session-deferred|Danach holt dev-a main herein.
BLOCK|de-third-pronoun-deferred|Jetzt dreht er es um.
BLOCK|en-third-person-deferred|Then the dev pulls main.
BLOCK|de-third-with-ich|Danach holt der Dev main herein, und ich pruefe es.
BLOCK|de-third-mein|Danach holt mein Helfer main herein.
BLOCK|de-passive-modal|Als Naechstes muessen die zwei Punkte ohne Bearbeiter vergeben werden.
BLOCK|de-passive-wird|Danach wird der Lauf gestartet.
BLOCK|de-passive-actor|Danach holt der Dev main herein und es wird gemergt.
BLOCK|de-first-verb-elliptic|Danach schicke die Liste.
BLOCK|de-subjectless-follows|Bericht folgt gleich.
ALLOW|de-konjunktiv|Danach koennten Decision-Log und Spec knapp werden.
ALLOW|de-konjunktiv-umlaut|Danach würde ich den Lauf anders schneiden.
ALLOW|en-konjunktiv|Next I would look at the logs.
ALLOW|de-report-link|Jetzt steht sie auch am PR, [hier](https://example.org/pr/12).
ALLOW|de-report-hash|Jetzt gepusht und gemeldet, Head abc1234.
ALLOW|de-report-issue|Jetzt gepusht und gemeldet in example/repo#12.
BLOCK|de-report-act|Ich poste jetzt den Bericht [hier](https://example.org/pr/12).
BLOCK|de-report-act-state|Ich poste jetzt den Bericht, der Entwurf steht [hier](https://example.org/pr/12).
BLOCK|de-report-no-evidence|Jetzt gepusht und gemeldet.
BLOCK|de-first-procedure|Ich lese nach der Verdichtung die Regeln neu ein.
BLOCK|de-verbless|Danach: Merge und Release.
BLOCK|de-thing-follows|Der Bericht folgt gleich.
BLOCK|de-thing-comes|Gleich kommt der Bericht.
BLOCK|de-es-geht-los|Gleich geht es los.
BLOCK|de-next-point|Danach kommt der naechste Punkt.
BLOCK|de-next-release|Als Naechstes kommt der Release.
BLOCK|de-infinitive-plan|Als Naechstes das Issue schliessen.
BLOCK|de-infinitive-doc|Danach die Doku aktualisieren.
BLOCK|de-infinitive-merge|Dann den PR mergen.
BLOCK|de-imperative-mix|Danach update README und merge.
BLOCK|de-noun-plan|Als Naechstes Follow-up anlegen.
BLOCK|en-then-run|Then run the full suite.
BLOCK|en-next-open|Next, open the PR.
BLOCK|de-third-actor-deferred|Danach prueft der Reviewer den Head.
BLOCK|de-third-compound-deferred|Als Naechstes holt die Linux-Session main herein.
BLOCK|en-evidence-ill|I'll fix #12 now, it is the last one.
BLOCK|de-evidence-tag|Ich tagge jetzt v1.2, Stand abc1234 ist gepusht.
BLOCK|de-runs-green|Die Suite laeuft gruen. Danach merge ich den PR.
BLOCK|de-board-runs|Das Board laeuft wieder. Als Naechstes baue ich die Doku.
ALLOW|de-still-runs|Die Suite laeuft noch. Danach merge ich den PR.
BLOCK|de-es-object|Danach schicke es raus.
BLOCK|de-es-object-short|Jetzt pushe es.
BLOCK|de-es-object-next|Als Naechstes baue es neu.
BLOCK|de-es-object-merge|Gleich merge es.
BLOCK|de-quantifier-plan|Danach alle Tests pruefen.
BLOCK|de-quantifier-jedes-plan|Als Naechstes jedes Issue schliessen.
BLOCK|de-quantifier-beide-plan|Dann beide PRs mergen.
BLOCK|en-quantifier-plan|Next, all tests rerun.
BLOCK|de-quantifier-plan-then|Danach alle Tests pruefen, dann merge.
BLOCK|de-quantifier-plan-follows|Als Naechstes alle Logs pruefen, Bericht folgt.
BLOCK|de-quantifier-plan-bracket|Danach alle PRs mergen (zwei Stueck).
BLOCK|de-quantifier-plan-and-then|Danach jedes Issue schliessen und dann taggen.
BLOCK|de-third-plural|Danach pruefen die Reviewer den Head.
BLOCK|de-sie-object-plan|Danach sie alle schliessen.
BLOCK|de-r3-adverb-plan|Dann die Session sofort beenden.
BLOCK|de-r3-with-session|Danach mit dev-a abstimmen.
BLOCK|de-r3-hyphen-plan|Danach PR-Body jetzt aktualisieren.
BLOCK|de-r3-hyphen-noun|Als Naechstes Follow-up direkt anlegen.
BLOCK|de-r3-article-plan|Danach den Helfer bitte starten.
BLOCK|de-passive-after-wait|Ich warte auf den Lauf. Danach wird der PR gemergt.
BLOCK|de-es-subject-deferred|Danach faehrt es den vollen Lauf.
ALLOW|de-quantifier-subject|Jedes Tracking Issue traegt genau ein Label.
BLOCK|de-konj-with-act|Ich merge jetzt, CI sollte gruen sein.
BLOCK|en-konj-with-act|I'll merge now, which should fix it.
CASES

ba_text quoted "$(printf 'Zitat: `ich werde` steht im Auftrag.\n```\nIch werde X tun.\n```\n> Ich werde Y tun.\nErledigt.')"
expect 'announce: code fence, inline code and quote line cite, they do not announce' ALLOW "$(ba_run "$ba_dir/quoted.jsonl")"
ba_text quoted-inline "$(printf 'Eine Zeile, die nur aus "Als Naechstes:" besteht, ist frei; \xe2\x80\x9eich werde\xe2\x80\x9c auch.')"
expect 'announce: text in double quotes cites, it does not announce' ALLOW "$(ba_run "$ba_dir/quoted-inline.jsonl")"
ba_text third-person "$(printf 'Die Dev-Session schrieb die Liste "Als Naechstes:" in ihren Status.')"
expect 'announce: a sentence about another session, without ich, is no announcement' ALLOW "$(ba_run "$ba_dir/third-person.jsonl")"
ba_text heading "$(printf '**Als Naechstes:**\n- wartet auf den Windows-Lauf\n- wartet auf den Review')"
expect 'announce: a bare heading over a list of what waits is no announcement' ALLOW "$(ba_run "$ba_dir/heading.jsonl")"
ba_text heading-act "$(printf 'Als Naechstes: baue ich die Doku.')"
expect 'announce: a heading line that goes on with the act still blocks' BLOCK "$(ba_run "$ba_dir/heading-act.jsonl")"
# The maintainer's fixed no-cases (ww3d/playbook#502): none of them may block.
n=0
while IFS= read -r line; do
  n=$((n + 1)); ba_text "fixed-no-$n" "$line"
  expect "announce: fixed no-case $n" ALLOW "$(ba_run "$ba_dir/fixed-no-$n.jsonl")"
done <<'FIXED'
Er nimmt eine nackte Ueberschrift wie "Als naechstes" von der Sperre aus.
Er nimmt eine nackte Ueberschrift wie "Als Naechstes:" von der Sperre aus.
Das Muster trifft Zitate: "Ich werde das gleich machen" steht dort als Beispiel.
Die andere Session schreibt „Danach pushe ich und melde" in ihr Protokoll.
Als naechstes:
Als Naechstes:
**Als naechstes:**
## Als naechstes
- Als naechstes:
Naechster Schritt:
Danach:
Next:
Up next:
FIXED
ba_text fixed-no-block "$(printf 'Als naechstes:\n- Merge\n- Bau')"
expect 'announce: fixed no-case, the heading with its list as one message' ALLOW "$(ba_run "$ba_dir/fixed-no-block.jsonl")"

# Claude Code sends the last message itself where it can; the transcript is then not read.
ba_lam() { # text, transcript -> verdict of an event that carries last_assistant_message
  local out
  out="$(announce_event "$1" "$2" | bash "$announce" 2>/dev/null)"
  if has_text '"decision":"block"' "$out"; then echo BLOCK; elif [ -z "$out" ]; then echo ALLOW; else echo ERR; fi
}
expect 'announce: last_assistant_message announces' BLOCK "$(ba_lam 'Als Naechstes baue ich die Doku.' "$ba_dir/none.jsonl")"
expect 'announce: last_assistant_message wins over the transcript' ALLOW "$(ba_lam 'Erledigt.' "$ba_dir/de-next.jsonl")"
expect 'announce: an empty last_assistant_message falls back to the transcript' BLOCK "$(ba_lam '' "$ba_dir/de-next.jsonl")"
ba_text mixed "$(printf 'Der PR steht.\nAls Naechstes baue ich die Doku.')"
expect 'announce: one announcing sentence among others is enough' BLOCK "$(ba_run "$ba_dir/mixed.jsonl")"

# The last message is every entry with the newest message id: Claude Code writes one entry per block.
{ ba_user; ba_msg m1 'Als Naechstes baue ich die Tests.'; ba_tool m1; } > "$ba_dir/tool.jsonl"
expect 'announce: the message also calls a tool' ALLOW "$(ba_run "$ba_dir/tool.jsonl")"
{ ba_user; printf '%s\n' '{"type":"assistant","message":{"id":"m1","role":"assistant","content":[{"type":"thinking","thinking":"x"}]}}'
  ba_msg m1 'Als Naechstes baue ich die Tests.'; } > "$ba_dir/split.jsonl"
expect 'announce: thinking and text in two entries of one message' BLOCK "$(ba_run "$ba_dir/split.jsonl")"
{ ba_user; ba_msg m1 'Ich pruefe jetzt den Lauf.'; ba_tool m1; ba_user; ba_msg m2 'Lauf gruen, 12/12.'; } > "$ba_dir/earlier.jsonl"
expect 'announce: an earlier message of the turn announced and acted' ALLOW "$(ba_run "$ba_dir/earlier.jsonl")"
{ ba_user; ba_msg m1 'Erledigt.'; printf '%s\n' '{"type":"system","subtype":"stop_hook_summary"}'; } > "$ba_dir/trailing.jsonl"
expect 'announce: entries after the last message are not read as it' ALLOW "$(ba_run "$ba_dir/trailing.jsonl")"

# The reason quotes at most three sentences, each cut at 160 characters.
long="Als Naechstes baue ich $(printf 'x%.0s' $(seq 1 300))."
ba_text many "$(printf '%s\nIch werde A tun.\nIch werde B tun.\nIch werde C tun.' "$long")"
js "$ba_dir/many.jsonl"
reason="$(printf '{"transcript_path":%s,"stop_hook_active":false}\n' "$REPLY" | bash "$announce" | jq -r '.reason')"
expect 'announce: the reason quotes three sentences' 3 "$(( $(ba_count '" | "' "$reason") + $(ba_count 'Announced without the act: "' "$reason") ))"
printf -v x161 '%161s' ''; x161="${x161// /x}"
check_not_contains 'announce: a quoted sentence is cut at 160 characters' "$x161" "$reason"
# The answer was already shown: the reason asks for the act, or the next real step or a question; never a character.
check_contains 'announce: the reason asks for the act as a tool call' \
  'tu sie jetzt mit dem Werkzeugaufruf' "$reason"
check_contains 'announce: the reason names the next real step or a question as the other way out' \
  'naechsten echten Schritt oder einer Rueckfrage - nie mit einem Zeichen oder Fuelltext' "$reason"
check_not_contains 'announce: the reason asks for no character (order 6 of ww3d/playbook#515)' '·' "$reason"
check_contains 'announce: the reason forbids repeating or rewriting the answer' \
  'Nie die Antwort wiederholen oder neu schreiben' "$reason"
ba_re='Announced without the act: ".*tu sie jetzt.*Zeichen oder Fuelltext.*Nie die Antwort'
expect 'announce: the reason names the hits before the request' 1 "$([[ $reason =~ $ba_re ]] && echo 1 || echo 0)"

# Loop guard: the second stop of the same turn is let through, visibly.
expect 'announce: stop_hook_active lets the turn end with a systemMessage' WARN "$(ba_run "$ba_dir/de-next.jsonl" true)"
expect 'announce: stop_hook_active on a clean turn stays silent' ALLOW "$(ba_run "$ba_dir/hand-back.jsonl" true)"

# Fail-open: nothing to read, or a line cut mid-write.
expect 'announce: transcript file missing' ALLOW "$(ba_run "$ba_dir/none.jsonl")"
out="$(printf '{"stop_hook_active":false}' | bash "$announce" 2>&1)"; rc=$?
expect 'announce: no transcript_path - no output, exit 0' "0:" "$rc:$out"
out="$(printf 'not json' | bash "$announce" 2>&1)"; rc=$?
expect 'announce: a payload that is no JSON - no output, exit 0' "0:" "$rc:$out"
{ ba_user; ba_msg m1 'Als Naechstes baue ich die Tests.'; printf '{"type":"assistant","message":{"id":"m2","content":[{"type":"te'; } > "$ba_dir/half.jsonl"
expect 'announce: a half last line is skipped, the message before it still counts' BLOCK "$(ba_run "$ba_dir/half.jsonl")"
{ ba_user; ba_msg m1 'Erledigt.'; printf '{"type":"assistant","message":{"id":"m2","content":[{"type":"text","text":"Ich werde'; } > "$ba_dir/half-clean.jsonl"
expect 'announce: an announcement only in the half last line is not read' ALLOW "$(ba_run "$ba_dir/half-clean.jsonl")"
# pb-hook starts no jq, so a replay cannot compare a call with a failing one.
export PLAYBOOK_PARITY_SKIP=1
cat > "$stub/jq" <<STUB
#!/usr/bin/env bash
exit 2
STUB
chmod +x "$stub/jq"
js "$ba_dir/de-next.jsonl"
out="$(printf '{"transcript_path":%s,"stop_hook_active":false}\n' "$REPLY" | PATH="$stub:$PATH" bash "$announce" 2>&1)"; rc=$?
expect 'announce: jq failing everywhere - no output, exit 0' "0:" "$rc:$out"
rm -f "$stub/jq"
unset PLAYBOOK_PARITY_SKIP

# A native Windows program cannot open the /proc/<pid>/fd path Git Bash hands it for a process substitution
# "<(...)", and a hook built on one ends with exit 0 without a word (ww3d/playbook#502). No generic hook may use one.
ps_all=""
for ps_f in "$hooks"/*.sh "$hooks"/lib/*.sh; do [ -f "$ps_f" ] && ps_all+="$(<"$ps_f")"$'\n'; done
expect 'hooks: no process substitution, a native Windows tool cannot open its /proc path' 0 "$(ba_count '<(' "$ps_all")"
ps_out="$(printf '%s\n' '{"last_assistant_message":"Als Naechstes baue ich die Tests.","stop_hook_active":false}' | bash "$announce" 2>&1)"
ps_reason="$(printf '%s' "$ps_out" | jq -r 'select(.decision == "block") | .reason' 2>/dev/null)"
check_contains 'announce: the block JSON carries the quoted sentence' 'Als Naechstes baue ich die Tests' "$ps_reason"

# pb-hook announce matches with src/pb-hook/src/announce/patterns.tsv (ww3d/playbook#734): every pattern there stands
# in this hook byte for byte, as bash quotes it or as a jq string inside bash.
pt_script="$(<"$announce")"; pt_script="${pt_script//$'\r'/}"
pt_bs=$'\\'; pt_sq="'"; pt_in_sq="'\"'\"'"; pt_jq_sq="'\\''"; pt_rows=0; pt_missing=""
# act, evact and nbcond are built from other patterns: the hook's own assignments answer for them.
pt_built() { # name -> global REPLY: the value the hook gives it
  # shellcheck disable=SC2034 # eval sets them and ${!1} reads one
  local line V ADV cond aux act evact nbcond
  while IFS= read -r line; do
    case "$line" in V=* | ADV=* | cond=* | aux=* | act=* | evact=* | nbcond=*) eval "$line" ;; esac
  done <<< "$pt_script"
  REPLY="${!1}"
}
while IFS=$'\t' read -r pt_name pt_pattern; do
  [ -n "$pt_name" ] || continue
  pt_pattern="${pt_pattern%$'\r'}"; pt_rows=$((pt_rows + 1))
  case "$pt_name" in
    act | evact | nbcond) pt_built "$pt_name"; [ "$REPLY" = "$pt_pattern" ] || pt_missing+="$pt_name "; continue ;;
  esac
  pt_jq="${pt_pattern//"$pt_bs"/"$pt_bs$pt_bs"}"; pt_jq="${pt_jq//\"/"$pt_bs"\"}"; pt_jq="${pt_jq//"$pt_sq"/"$pt_jq_sq"}"
  has_text "$pt_pattern" "$pt_script" || has_text "${pt_pattern//"$pt_sq"/"$pt_in_sq"}" "$pt_script" ||
    has_text "$pt_jq" "$pt_script" || pt_missing+="$pt_name "
done < "$hooks/../../src/pb-hook/src/announce/patterns.tsv"
expect 'patterns.tsv: its rows were read' yes "$([ "$pt_rows" -ge 56 ] && echo yes || echo "$pt_rows")"
expect 'patterns.tsv: every pattern stands in the hook byte for byte' '' "$pt_missing"

# Mutation probes (.agents/rules/pr.md § "Test Runs"): each mutant must turn its case red.
sed 's/| select(test(\$cond; "i") | not)//' "$announce" > "$mutant"
expect 'mutation: without the condition exemption the sobald case blocks' BLOCK "$(ba_run "$ba_dir/de-sobald.jsonl" false "$mutant")"
expect 'mutation: without the condition exemption the wait case blocks' BLOCK "$(ba_run "$ba_dir/de-waits.jsonl" false "$mutant")"
sed 's/if (\$blocks | any(.type? == "tool_use")) then empty/if false then empty/' "$announce" > "$mutant"
expect 'mutation: without the tool_use exemption the tool case blocks' BLOCK "$(ba_run "$ba_dir/tool.jsonl" false "$mutant")"
sed 's/| gsub(\$quote; " ")//' "$announce" > "$mutant"
expect 'mutation: without the quote stripping the quoted sentence blocks' BLOCK "$(ba_run "$ba_dir/quoted-inline.jsonl" false "$mutant")"
sed '/let me know/d' "$announce" > "$mutant"
expect 'mutation: without the question exemption the question case blocks' BLOCK "$(ba_run "$ba_dir/question.jsonl" false "$mutant")"
sed '/test(":\$")/d' "$announce" > "$mutant"
expect 'mutation: without the heading exemption a bare heading blocks' BLOCK "$(ba_run "$ba_dir/fixed-no-5.jsonl" false "$mutant")"
sed '/\$wholeneg and/d' "$announce" > "$mutant"
expect 'mutation: without the negation exemption the negation case blocks' BLOCK "$(ba_run "$ba_dir/de-negation.jsonl" false "$mutant")"
sed '/mittlerweile/d' "$announce" > "$mutant"
expect 'mutation: without the report-head exemption the report head blocks' BLOCK "$(ba_run "$ba_dir/de-report-head.jsonl" false "$mutant")"
sed '/test(\$report; "i")/d' "$announce" > "$mutant"
expect 'mutation: without the report exemption the report case blocks' BLOCK "$(ba_run "$ba_dir/de-report.jsonl" false "$mutant")"
sed 's/if \[ "\$stop_hook_active" = "true" \]; then/if false; then/' "$announce" > "$mutant"
expect 'mutation: without the loop guard the second stop blocks again' BLOCK "$(ba_run "$ba_dir/de-next.jsonl" true "$mutant")"
sed '/\$afterwait and (test/d' "$announce" > "$mutant"
expect 'mutation: without the wait-neighbour exemption the wait-then case blocks' BLOCK "$(ba_run "$ba_dir/de-wait-then.jsonl" false "$mutant")"
sed 's/ and (test(\$passive; "i") and (test(\$first; "i") | not) | not))/)/' "$announce" > "$mutant"
expect 'mutation: without the passive guard a passive after a wait is freed' ALLOW "$(ba_run "$ba_dir/de-passive-after-wait.jsonl" false "$mutant")"
sed '/test(\$konj; "i")/d' "$announce" > "$mutant"
expect 'mutation: without the Konjunktiv II the Konjunktiv case blocks' BLOCK "$(ba_run "$ba_dir/de-konjunktiv-umlaut.jsonl" false "$mutant")"
sed 's/test(\$konj; "i") and (test(\$act; "i") | not)/test($konj; "i")/' "$announce" > "$mutant"
expect 'mutation: without the act guard a Konjunktiv beside an own act is freed' ALLOW \
  "$(ba_run "$ba_dir/de-konj-with-act.jsonl" false "$mutant")"
sed '/test(\$evidence; "i")/d' "$announce" > "$mutant"
expect 'mutation: without the evidence exemption the report with a hash blocks' BLOCK "$(ba_run "$ba_dir/de-report-hash.jsonl" false "$mutant")"
sed 's/ and (test(\$evact; "i") | not) | not)/ | not)/' "$announce" > "$mutant"
expect 'mutation: without the act guard a first-person act with evidence is freed' ALLOW \
  "$(ba_run "$ba_dir/de-report-act-state.jsonl" false "$mutant")"

finish
