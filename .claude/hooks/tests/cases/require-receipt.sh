#!/usr/bin/env bash
# Hook suite section: require-receipt.sh, the Stop hook against the read receipt
# Run alone: bash .claude/hooks/tests/cases/require-receipt.sh
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck disable=SC2016 # the test inputs hold shell syntax ($(...), $VAR) as text, never to expand
# shellcheck source=SCRIPTDIR/../harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/../harness.sh"
use_receipt_proj
export CLAUDE_PROJECT_DIR="$receipt_proj"

echo "== require-receipt.sh never blocks for a missing receipt (ww3d/playbook#435) =="
for f in no-receipt with-receipt with-block-in-fence echo-block-crlf \
         block-quoted-midline block-head-midline block-mem-midline block-core-prefix echo-head-only resumed quote-only drift trunc-no-receipt trunc-then-receipt \
         echo-receipt echo-unrun echo-redirect echo-refused echo-then-resumed \
         receipt-ss-receipt receipt-resume-turn receipt-fork-turn receipt-startup-turn \
         receipt-then-compact receipt-then-compact-hook echo-then-compact compact-then-receipt \
         receipt-then-clear clear-then-receipt mem-only split-messages old-format \
         compact-no-sessionstart other-hook-no-sessionstart; do
  out="$(stop_in "$fix/$f.jsonl" false '' Stop | bash "$stop" 2>&1)"
  if   has_text '"decision":"block"' "$out"; then v=BLOCK
  elif has_text 'systemMessage' "$out"; then v=DRIFT
  elif [ -z "$out" ]; then v=ALLOW; else v="ERR"; fi
  case "$f" in
    # The start hook shows the receipt, so a missing, quoted, split or stale one is no reason to hold
    # the turn end: every case passes, whatever the transcript holds; only the schema drift speaks.
    drift) want=DRIFT ;;
    *) want=ALLOW ;;
  esac
  if [ "$v" = "$want" ]; then ok "stop hook on $f" "$v"; else bad "stop hook on $f" "$v" "$want"; fi
done

echo "== require-receipt.sh: a missing receipt passes on every stop, the loop guard included =="
stop_verdict() { # transcript, stop_hook_active as a jq literal
  local out
  out="$(stop_in "$1" "$2" '' Stop | bash "$stop" 2>&1)"
  if   has_text '"decision":"block"' "$out"; then printf 'BLOCK'
  elif [ -z "$out" ]; then printf 'ALLOW'; else printf 'ERR'; fi
}
chk_stop() { # label, expected, transcript, stop_hook_active
  local v; v="$(stop_verdict "$3" "$4")"
  if [ "$v" = "$2" ]; then ok "$1" "$v"; else bad "$1" "$v" "$2"; fi
}
chk_stop 'no receipt, first stop'                   ALLOW "$fix/no-receipt.jsonl"   false
chk_stop 'no receipt, stop after a block'           ALLOW "$fix/no-receipt.jsonl"   true
chk_stop 'receipt present, stop after a block'      ALLOW "$fix/with-receipt.jsonl" true
chk_stop 'no receipt, stop_hook_active as a string' ALLOW "$fix/no-receipt.jsonl"   '"true"'
chk_stop 'no receipt after a compaction'            ALLOW "$fix/receipt-then-compact.jsonl" false

echo "== require-receipt.sh: a jq failure while building the block output must still exit 0 =="
# Issue ww3d/playbook#198 pt.3: the jq -cn calls that build this hook's own block/DRIFT
# output had no `|| true`. Shadow jq so that only a `-cn` invocation fails (exit
# 2, like a real jq system error) while every other call (the -Rrs verdict
# computation) still runs for real - found by mutation: removing `|| true` from
# either call leaves this red.
cat > "$stub/jq" <<STUB
#!/usr/bin/env bash
for a in "\$@"; do [ "\$a" = "-cn" ] && exit 2; done
exec "$real_jq" "\$@"
STUB
chmod +x "$stub/jq"
# The UNREAD block is the one a receipt can still cause: a green line with no read behind it.
# parity.sh leaves this call out: pb-hook stop starts no jq that could fail.
jq_tmp="$fix/jq-fail-tmp"; mkdir -p "$jq_tmp/claude-rule-gate"; : > "$jq_tmp/claude-rule-gate/jqf-recorder.on"
out="$(stop_in "$fix/c1-receipt.jsonl" false jqf \
  | PLAYBOOK_PARITY_SKIP=1 PATH="$stub:$PATH" TMPDIR="$jq_tmp" bash "$stop" 2>&1)"; rc=$?
if [ "$rc" = 0 ]; then
  ok "UNREAD-branch jq failure still exits 0" "rc=0"
else
  bad "UNREAD-branch jq failure still exits 0" "rc=$rc" "rc=0"
fi
rm -f "$stub/jq"

echo "== require-receipt.sh: jq judges only the lines that can matter =="
# A transcript without a SessionStart or compaction line holds nothing to block, so the verdict
# jq never starts (two starts read the event); with such a line it starts once more.
printf '#!/usr/bin/env bash\nprintf "jq\\n" >> "%s"\nexec "%s" "$@"\n' "$calls" "$real_jq" > "$stub/jq"
chmod +x "$stub/jq"
noise="$fix/stop-noise.jsonl"
for i in $(seq 1 200); do
  printf '{"type":"assistant","message":{"role":"assistant","content":[{"type":"text","text":"Arbeit %s"}]}}\n' "$i"
done > "$noise"
stop_jq_starts() { # transcript
  : > "$calls"
  # A project of its own: tick lists registered in the checkout would start the guard.
  mkdir -p "$fix/jq-proj"
  stop_in "$1" false '' Stop | PATH="$stub:$PATH" CLAUDE_PROJECT_DIR="$fix/jq-proj" bash "$stop" >/dev/null 2>&1
  local n=0 l
  while IFS= read -r l; do [ "$l" = jq ] && n=$((n + 1)); done < "$calls"
  echo "$n"
}
expect 'a transcript without markers: the verdict jq does not start' 2 "$(stop_jq_starts "$noise")"
expect 'a transcript with a SessionStart: the verdict jq starts'      3 "$(stop_jq_starts "$fix/with-receipt.jsonl")"
rm -f "$stub/jq"

finish
