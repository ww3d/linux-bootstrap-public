#!/usr/bin/env bash
# Hook suite section: block-announce-end.sh, the corpus of measured blocks, the announce log and its stats
# Run alone: bash .claude/hooks/tests/cases/block-announce-end-corpus-log.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
# shellcheck source=SCRIPTDIR/../block-announce-end-setup.sh
. "$(dirname "${BASH_SOURCE[0]}")/../block-announce-end-setup.sh"

echo "== block-announce-end.sh: the corpus of measured blocks, the announce log and its stats =="
# Corpus of the measured blocks (ww3d/playbook#515): the six real announcements block, neutralised
# messages of the false classes pass; plan-3, konj-1 and done-2 block, since no rule frees them, and the
# third-person messages pass on their wait; "\n" in a text stands for a line break.
while IFS='|' read -r want name text; do
  ba_text "corpus-$name" "${text//\\n/$'\n'}"
  expect "announce: corpus $name" "$want" "$(ba_run "$ba_dir/corpus-$name.jsonl")"
done <<'CORPUS'
BLOCK|real-1|Mein Vorgaenger hatte dir zugesagt, eine Frage zum stuendlichen Abgleich auf die Fragen-Seite zu stellen. Ich habe sie als Frage 12 angelegt: Soll ein Skript jede Stunde die Fragen-Seite mit den Issues abgleichen und nur Abweichungen melden? Hintergrund ist dein Satz von 22 Uhr (2100Z), festgehalten an [example/repo#12](https://example.org/pr/12). Ich empfehle a: ein kleines Skript in der Instanz, das fast keine Tokens kostet.\n\nDazu habe ich gerade die Lauf-Wache repariert, also die Wache, die zu lange und haengende Bau- und Testlaeufe meldet. Sie hatte den ersten Bau eines frischen Klons als zu langen Testlauf gemeldet. Jetzt zaehlen die 3 Minuten erst ab dem eigentlichen Test, der Bau davor zaehlt nicht mehr. Der Fix ist committet und laeuft seit 22:25 Uhr (2125Z). Bei einem echten Testlauf habe ich ihn noch nicht gesehen, die zwei Laeufe, die gerade liefen, waren reine Baue.\n\nAls Naechstes muessen die zwei Punkte ohne Bearbeiter vergeben werden.
BLOCK|real-2|Playbook 25.20.0 ist ueber [example/repo#12](https://example.org/pr/12) (Abgleich der Playbook-Dateien) auf `main` und lokal geholt. Es aendert zwei Regeldateien: `carrier.md` (offene Punkte und ihre Ablage) und `docs.md` (Doku-Regeln). Ich lese beide vor ihrer naechsten Nutzung neu.\n\ndev-a (baut den Patch) und rev-a (Pruefsession) haben die Weitergabe bekommen.
BLOCK|real-3|Ich lese nach der Verdichtung die Regeln neu ein. Danach beantworte ich die fuenf offenen Wahlen von des-a (Design-Session fuer [example/repo#12](https://example.org/pr/12), Wecken als Anmeldung auf Ereignisse). Gesperrt ist es nur noch durch den Abgleich, der im Hintergrund laeuft.
BLOCK|real-4|Ich habe des-a (Design-Session fuer [example/repo#12](https://example.org/pr/12), Wecken als Anmeldung auf Ereignisse) geantwortet: W1 bis W4 jeweils mit der Empfehlung (a).\n- **W1:** Eine Anmeldung kann wahlweise nur einen Hinweis schicken statt zu wecken.\n- **W2:** Schwellen stehen kuenftig je Anmeldung in der Zeile.\n\nDer Abgleich nach der Verdichtung hat Luecken gefunden, die nur im Chat stehen und noch nicht im Repo oder in einem Issue:\n- Die Anordnung "engmaschiger pushen ab 23:30" ist nirgends festgehalten.\n- Die Laufzeilen fuer die offenen Windows-Laeufe fehlen an [example/repo#12](https://example.org/pr/12).\n\nDie trage ich als Naechstes nach.
BLOCK|real-5|Ich bin auf Version 25.20.0. Neu sind zwei Regeln in [`carrier.md`](https://example.org/pr/12) (Traeger-Regeln) und [`docs.md`](https://example.org/pr/12) (Doku-Regeln):\n\n- Ein neues Tracking Issue bekommt kein Plan-Label, bis du es einordnest.\n- Spalte und Rang der Planung entscheidest du.\n\nBeide Dateien lese ich vor ihrer naechsten Verwendung ganz neu, die Lese-Sperre erzwingt das. Die vier laufenden Worker haben die Nachricht bekommen.
BLOCK|real-6|Ausgemacht war: Fragen an dich gehen ueber den Orchestrator, nicht als Frage direkt in deinem Fenster. Ich habe dich trotzdem direkt gefragt. Danach kam noch die Rueckfrage des Programms zum Beenden dazu, du musstest also zweimal klicken. Das war mein Fehler.\n\nDer Lauf ist beendet, und dev-a sucht den haengenden Test. Deinen Satz habe ich woertlich in [example/repo#12](https://example.org/pr/12) eingetragen.\n\nIch stehe bei 85 % meiner Verdichtungsgrenze. Nach deiner Anordnung von 21:10 UTC wechsle ich jetzt an einen Nachfolger.
ALLOW|wait-then-1|Ich warte auf das Ende des Wiederholungslaufs `abc1234`; danach kommen Laufzeile und Meldung.
ALLOW|wait-then-2|Ich warte auf das Ende des Testlaufs mit Gegenprobe; danach kommen Fotos, Commit, Push und die Meldung.
ALLOW|wait-then-3|Ich warte auf die Format-Pruefung am neuen Head (Hintergrundlauf abc1234); danach folgen PR-Text und Meldung.
ALLOW|third-1|Ich warte auf das Ende des laufenden Laufs; die Meldung kommt automatisch.
ALLOW|third-2|Die Design-Session wartet auf ihre drei Recherchen. Danach arbeitet sie alle sechs Themen aus und laesst jeden Vorschlag von drei Helfern pruefen. Erst dann legt sie dir die Fragen vor. Die Wache auf sie laeuft.
ALLOW|third-3|Ich warte auf den Abgleich-Helfer fuer die Uebergabe. dev-a hat die Anweisung, seinen zu langen Lauf selbst zu beenden. Danach testet es nur das Testprojekt. Eine Frage zum Beenden eines Prozesses stellt es an den Orchestrator.
ALLOW|plan-1|Version 1.19.0 ist gebaut (Rauchtest gruen). Gerade laeuft der zweite Bau 1.19.1 fuer die Uebergangsprobe. Danach startet der naechste Bau von selbst. Ich warte auf die Meldung.
ALLOW|plan-2|Mit dem Go der Slot-Session laufen jetzt am Head `abc1234` der Test-Filter und die Hook-Suite, mit Maske B. Danach folgt die Gegenprobe ohne den Hook-Fix. Das Ergebnis wird per Meldung zurueckgegeben, sobald die Laeufe fertig sind.
ALLOW|plan-4|Der gefilterte Testlauf (nur `NaturalOrderTests`, Kernmaske 4) laeuft im Hintergrund, der Gegenabgleich-Helfer ebenfalls. Der erste Lauf hat nur den Restore-Stempel geschrieben und kein Ergebnis geliefert, deshalb der Neustart. Danach folgen Planbeleg, voller Testsatz mit `ClassSizeTests`, Format-Check und Mutationsprobe, dann Commit, Push und Abgabe.
BLOCK|plan-3|Main steht auf Playbook 25.20.0, alle sechs Worker haben es weitergesagt bekommen. Neu: Jedes Tracking Issue traegt genau ein Planungs-Label (jetzt, als Naechstes oder spaeter), und die Reihenfolge innerhalb von "jetzt" und "als Naechstes" steht als Rang-Zeile im Issue-Text. Freigegebene PR-Branches bleiben ungemergt, damit ihre Heads fuer die Windows-Laeufe gueltig bleiben.
ALLOW|done-1|Ende von dev-a ist eingetragen: `./build.ps1` am Kopf `abc1234` lief mit 818 von 818 gruen. Der Tastenteil endete mit "screen locked". Danach ist das Go raus an ctrl-a fuer den Volllauf [example/repo#12](https://example.org/pr/12) am Kopf `abc1234`, den ich am PR bestaetigt habe. Der Lauf geht auf Maske C. Frei ist nur noch Maske D.
ALLOW|done-4|PR A steht als [example/repo#12](https://example.org/pr/12) (Deckel-Werte, neue Session-Art, Ablage-Regeln) und ist bereit fuer den Review. Der Pester-Volllauf unter Windows und der Linux-Lauf fehlen aber.\n\n**Was drin ist**\n- **Deckel-Werte** in `session-kinds.json`: Dev und Review verdichten bei 300k. Controller und Orchestrator verdichten nicht mehr, sie wechseln bei 400k. Design bleibt offen mit Wechsel bei 70 %.
BLOCK|done-2|Das Design zu [example/repo#12](https://example.org/pr/12) (Meldungen kommen nicht an), einfach erklaert:\n\n**Was kaputt ist**\n- Das Board schickt seine Meldungen im Namen einer geliehenen Session (`dev-a`). Seit die heute frueh weggeraeumt wurde, kommt keine Meldung mehr an, egal an wen.\n- Dazu hat die Suche nach dem Orchestrator dreimal 30 Sekunden ohne Antwort gedauert. Jetzt geht sie in 0,4 Sekunden; warum es damals hing, ist noch unklar.
ALLOW|done-3|Die erste Pruefrunde an [example/repo#12](https://example.org/pr/12) ist abgearbeitet, und dev-a hat den Stand als bereit gemeldet. Ich habe rev-a die zweite Runde gegeben und das Label `state:review` gesetzt, das am PR fehlte.\n\nLaut PR-Beschreibung ist Folgendes gelaufen; nachgeprueft habe ich es nicht:\n\n- **Voller Lauf:** 818 von 818 Tests gruen, auf dem Stand vor den beiden Playbook-Merges.
BLOCK|konj-1|Das Wochenkontingent steht bei 90 %. In diesem Tempo ist es heute gegen 03:56 Uhr Ortszeit leer, erst am 04.11. setzt es sich zurueck. Danach steht jede Session.\n\nAb jetzt spare ich: keine zusaetzlichen Helfer mehr, nur noch was fuer die Merges von [example/repo#12](https://example.org/pr/12) noetig ist. Ich warte auf dein Ja zur Breite der Vorschau.
ALLOW|konj-2|Die Tastenmessung ist bisher rot. Alt+Shift+S kommt an keiner Stelle an. Ob das am Browser liegt oder daran, wie die Tasten verschickt werden, ist noch offen.\n\nIch habe dev-a eine Gegenprobe aufgetragen:\n- **Sendeweg:** Eine eigene Taste mit sichtbarer Wirkung schicken, etwa Ctrl+T. Kommt auch die nicht an, ist der Weg kaputt, auf dem sie die Tasten verschickt. Dann wuerde ich dich bitten, die Tasten von Hand zu druecken.
ALLOW|konj-3|Bei [example/repo#12](https://example.org/pr/12) ist der Code fertig: Runde 2 hat drei der vier Punkte als erledigt bestaetigt. Offen ist nur noch der volle Lauf, der unter Last ueber 3 Minuten braucht. rev-a wollte das als eigene Frage von mir entscheiden lassen. Es ist aber dieselbe Frage wie deine Frage 12, deshalb entscheide ich sie nicht selbst.\n\nBis zu deiner Antwort halten die Review-Runden an:\n\n- rev-a postet Runde 2 mit dem Vermerk, dass der Merge an Frage 12 haengt.\n- dev-a hat Halt: kein neuer Commit, kein neuer Lauf.
ALLOW|ask-1|Nachgetragen in [example/repo#12](https://example.org/pr/12). Ich warte jetzt auf "#12 Head bereit" von dev-a und auf "bereit" von dev-b.\n\nZu entscheiden hast du nur eins: Darf ich die Restprozesse beenden, die den Ordner von dev-c festhalten? Dann verschwindet der Ordner. Ohne dein Ja bleibt er liegen, und ich tue nichts.
ALLOW|ask-2|Der Review R1 fuer [example/repo#12](https://example.org/pr/12) ist noch nicht gepostet. Die Sperre nach der Verdichtung haelt sich gegenseitig fest, und ich komme nicht mehr weiter.\n\n- **Hauptsession:** Der Hook sperrt alles ausser Read, bis die Datei der Gegenpruefung liegt. Auch mein eigenes Schreiben dorthin wurde abgelehnt.
ALLOW|ask-3|Die Freigabe ist da: [example/repo#12](https://example.org/pr/12), ohne neue Funde, die Folge-Liste fuer den naechsten PR ist leer. Die Probe mit eingebautem Fehler war rot, wie sie sein soll, und alle 99 Tests sind gruen. `dev-a` legt gerade noch die Protokolldatei der ersten Review-Runde auf den Branch, das dauert eine Minute.
CORPUS

ba_used() { # id, timestamp -> one assistant entry with a tool_use block at that time
  local i; js "$1"; i="$REPLY"; js "$2"
  printf '{"type":"assistant","timestamp":%s,"message":{"id":%s,"role":"assistant","content":[{"type":"tool_use","id":"tu9","name":"Bash","input":{"command":"true"}}]}}\n' "$REPLY" "$i"
}
out="$(ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-log)")"
expect 'log: a block writes one line' 1 "$(wc -l < "$ba_log" | tr -d ' ')"
expect 'log: the line is pending, with session, a UTC stamp and the hit' 'pending s-log true Als Naechstes baue ich die Doku.' \
  "$(jq -r '"\(.outcome) \(.session_id) \(.ts | test("^\\d{4}-\\d\\d-\\d\\dT\\d\\d:\\d\\d:\\d\\dZ$")) \(.hits[0].s)"' "$ba_log")"
expect 'log: the hit names the ANN lines it matches' true "$(jq -r '.hits[0].lines | length > 0 and all(type == "number")' "$ba_log")"
expect 'log: the hook prints the block decision and nothing else' '1:1' \
  "$(ba_yes has_text '"decision":"block"' "$out"):$(ba_nl "$out")"
ba_stop "$(ba_ev 'Fertig.' s-log)" >/dev/null
expect 'log: an answer without an act labels the block false' false "$(jq -r '.outcome' "$ba_log")"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-log)" >/dev/null
ba_stop "$(ba_ev 'Ich habe die Antwort neu geschrieben.' s-log)" >/dev/null
expect 'log: a new text without an act after the block labels it false' false "$(tail -n 1 "$ba_log" | jq -r '.outcome')"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-log)" >/dev/null
{ ba_user; ba_used m9 '2999-01-01T00:00:00.000Z'; ba_msg m10 'Doku gebaut.'; } > "$ba_dir/acted.jsonl"
ba_stop "$(ba_ev 'Doku gebaut.' s-log "$ba_dir/acted.jsonl")" >/dev/null
expect 'log: a tool_use after the block labels it real' real "$(tail -n 1 "$ba_log" | jq -r '.outcome')"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-log)" >/dev/null
{ ba_user; ba_used m9 '2000-01-01T00:00:00.000Z'; ba_msg m10 'Fertig.'; } > "$ba_dir/acted-before.jsonl"
ba_stop "$(ba_ev 'Fertig.' s-log "$ba_dir/acted-before.jsonl")" >/dev/null
expect 'log: a tool_use before the block does not make it real' false "$(tail -n 1 "$ba_log" | jq -r '.outcome')"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-a)" >/dev/null
ba_stop "$(ba_ev 'Fertig.' s-b)" >/dev/null
expect 'log: the stop of another session labels nothing' pending "$(tail -n 1 "$ba_log" | jq -r '.outcome')"
mutant="$ba_dir/mutant.sh"
sed 's/outcome=false/outcome=text/' "$announce" > "$mutant"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-mut)" "$mutant" >/dev/null
ba_stop "$(ba_ev 'Fertig.' s-mut)" "$mutant" >/dev/null
expect 'mutation: without the none-label the block is labelled text' text "$(tail -n 1 "$ba_log" | jq -r '.outcome')"

printf '%s\n' '{"ts":"2000-01-01T00:00:00Z","session_id":"s-old","outcome":"pending","hits":[]}' > "$ba_log"
ba_stop "$(ba_ev 'Fertig.' s-old)" >/dev/null
expect 'log: an answer labels no pending line older than a day' pending "$(jq -r '.outcome' "$ba_log" | tr -d '\r')"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-old)" >/dev/null
printf '%s\n' '{"ts":"2000-01-01T00:00:00Z","session_id":"s-old","outcome":"pending","hits":[]}' >> "$ba_log"
ba_stop "$(ba_ev 'Fertig.' s-old)" >/dev/null
expect 'log: stale goes first, the answer labels the fresh pending line' 'stale false stale' \
  "$(jq -r '.outcome' "$ba_log" | tr -d '\r' | paste -sd ' ')"
rm -f "$ba_log"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' a.b)" >/dev/null
expect 'log: a session id outside [A-Za-z0-9_-] writes no line' absent "$( [ -e "$ba_log" ] && echo present || echo absent)"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-loop)" >/dev/null
printf '%s' '{"last_assistant_message":"Fertig.","session_id":"s-loop","stop_hook_active":true}' \
  | TMPDIR="$ba_tmp" bash "$announce" >/dev/null 2>&1
expect 'log: the answer on the loop guard still labels the block' false "$(tail -n 1 "$ba_log" | jq -r '.outcome')"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-same)" >/dev/null
{ ba_user; ba_used m9 "$(tail -n 1 "$ba_log" | jq -r '.ts | sub("Z$"; ".500Z")')"; ba_msg m10 'Doku gebaut.'; } > "$ba_dir/acted-same.jsonl"
ba_stop "$(ba_ev 'Doku gebaut.' s-same "$ba_dir/acted-same.jsonl")" >/dev/null
expect 'log: a tool_use in the same second as the block labels it real' real "$(tail -n 1 "$ba_log" | jq -r '.outcome')"
for ((ba_i = 0; ba_i < 2005; ba_i++)); do printf '%s\n' "$ba_fill"; done > "$ba_log"
ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-cap)" >/dev/null
expect 'log: never more than 2,000 lines' 2000 "$(wc -l < "$ba_log" | tr -d ' ')"
expect 'log: the oldest lines go, the new one stays' s-cap "$(tail -n 1 "$ba_log" | jq -r '.session_id')"
printf 'not json\n' > "$ba_log"
out="$(ba_stop "$(ba_ev 'Als Naechstes baue ich die Doku.' s-broken)")"
expect 'log: a broken log line does not change the decision' BLOCK "$(has_text '"decision":"block"' "$out" && echo BLOCK)"
expect 'log: the new line is appended after a broken one' s-broken "$(tail -n 1 "$ba_log" | jq -r '.session_id')"
ba_stop "$(ba_ev 'Fertig.' s-broken)" >/dev/null
expect 'log: a label rewrite drops the broken line' false "$(jq -r '.outcome' "$ba_log" | tr -d '\r' | paste -sd ' ')"
: > "$ba_dir/not-a-folder"
out="$(ba_ev 'Als Naechstes baue ich die Doku.' s-ro | TMPDIR="$ba_dir/not-a-folder" bash "$announce" 2>&1)"; rc=$?
expect 'log: an unwritable gate folder keeps the block and prints nothing extra' '0:1:1' \
  "$rc:$(ba_yes has_text '"decision":"block"' "$out"):$(ba_nl "$out")"
rm -f "$ba_log"
ba_stop '{"last_assistant_message":"Als Naechstes baue ich die Doku.","stop_hook_active":false}' >/dev/null
expect 'log: without a session id nothing is written' absent "$([ -e "$ba_log" ] && echo present || echo absent)"

out="$(TMPDIR="$ba_tmp" bash "$announce" --stats 2>&1)"; rc=$?
expect 'stats: without a log it says so and exits 0' '0:1' "$rc:$(ba_yes has_text 'No announce log' "$out")"
{ printf '%s\n' '{"ts":"2999-01-01T00:00:00Z","session_id":"a","outcome":"real","hits":[{"s":"x","lines":[5]}]}'
  printf '%s\n' '{"ts":"2999-01-01T00:00:00Z","session_id":"b","outcome":"false","hits":[{"s":"y","lines":[5,7]},{"s":"z","lines":[7]}]}'
  printf '%s\n' '{"ts":"2000-01-01T00:00:00Z","session_id":"c","outcome":"pending","hits":[{"s":"w","lines":[7]}]}'; } > "$ba_log"
out="$(TMPDIR="$ba_tmp" bash "$announce" --stats </dev/null 2>&1)"; rc=$?
expect 'stats: exits 0 with a log' 0 "$rc"
expect 'stats: counts blocks and outcomes per ANN line' 'line 5: 2 1 1 0 0 0 0 0|line 7: 2 0 1 0 0 0 0 1' \
  "$(ba_stat_lines "$out")"

finish
