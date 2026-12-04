#!/usr/bin/env bash
#
# PreToolUse hook - kill guard. Generic, byte-identical across consumers.
#
# Core rule K5: "End a foreign process or a foreign AI session only after an explicit
# yes to exactly that action from the session's owner or the maintainer; for a process, the
# orchestrator's journaled grant counts as that yes." This hook is what
# turns the rule into a gate for the two shell tools (Bash, PowerShell). It recognises
# process-ending commands, nested ones included (`powershell -Command "..."`,
# `pwsh -c`, `cmd /c`, `bash -c`, a decoded `-EncodedCommand`), and answers:
#
#   allow an ending by number whose every target is the session's own - a descendant of its Claude Code process -
#         or no longer exists (ww3d/playbook#511), and, silently, anything else without an ending
#         (`kill -l`, `kill -0 1234`, every command without a verb).
#   allow an ending by number whose every foreign target holds a grant the orchestrator wrote with
#         lib/grant-kill.sh for this session and that process start, unexpired; the grant stays until its expiry or
#         until its process is gone, then moves to used/, and each pass is a journal line (ww3d/playbook#516, #531).
#   deny  every other ending by process number, one or several in the call (`kill 1234`, `kill 1 2`,
#         `Stop-Process -Id 1,2`, `taskkill /PID 1 /PID 2`, `kill 1; kill 2`, a CIM/WMI filter
#         on one process id) - the reason names each number, sends the question to the session's owner and
#         gives the orchestrator's grant-kill command per number. Also
#         an ending verb whose target the hook cannot read (a variable, an expression, an encoded command it
#         cannot decode, `.Kill()` in code). The session's process and its ancestors never pass; where the
#         process tree cannot be read, nothing by number passes.
#   web   In a web session (CLAUDE_CODE_REMOTE=true) every process of the container belongs to the session and no
#         foreign session runs there, so the orchestrator's grant, which lives on the local machine, could never
#         reach it (ww3d/playbook#712; the precedent is guard-shared-tmp.sh, silent in web sessions). Every ending
#         passes - by number, broad, by name, by filter, with a target the hook cannot read - except two, which stay
#         denied: a target only known at run time (a variable, a
#         substitution, a value from a pipeline or file: its number cannot be checked) and an ending by number of the
#         session's own Claude Code process or one of its ancestors (it would end the session); a name or a
#         filter that happens to match them is not checked. Where the process tree cannot be read, nothing by
#         number passes in a web session either. Locally nothing changes.
#   deny  broad ending: by name, one or several (`pkill x`, `taskkill /IM x.exe`,
#         `Stop-Process -Name x`), by pattern or filter (`pkill -f x`, `killall 'a*'`, `/IM *`,
#         `taskkill /FI`, a CIM/WMI filter on a name or command line), `kill 0` / `kill -1` / a
#         negative PID, a computed target list (`kill $(pgrep x)`), a loop or pipeline over a
#         process list (`Get-Process ... | Stop-Process`, `... | % { kill $_.Id }`,
#         `... | xargs kill`). A name hits every process of it; the reason points at the number.
#
# It never answers `ask`: a confirmation prompt waits for a click nobody gives (ww3d/playbook#511).
#
# A verb counts where a command can stand: at the start, after a separator (`;`, `&`, `&&`,
# `||`, `|`, an opening bracket, a backtick), after a keyword (`then`, `do`, `else`, `!`) or
# after a wrapper with its options (`sudo -u x`, `timeout 5`, `xargs -r`, `cmd /c`, `-Command`).
# Quoted text is an argument: a word inside it (`git commit -m "kill the flaky test"`,
# `rg "pkill"`) is not a command. Only the text after a shell flag (`-c`, `-Command`, `/c`,
# `eval`, `-e`) or an `ssh <host>` is code and stays readable. The body of a here-document or a
# PowerShell here-string is data as well; of an unquoted one, and of a double-quoted argument, only
# the command substitutions (`$(...)`, backticks) are read, since the shell runs those.
#
# Limits, by design: the guard reads the command text and runs nothing. A target held in a
# variable is denied, never resolved; a script file that kills is not opened.
#
# Fail-open like the other hooks: no jq, an unparsable payload or an empty command all exit 0.
#
# Cost. Started by `pb-hook pre-tool` for the Bash and PowerShell calls its fast path cannot rule
# out. lib/stdin.sh reads the first 4 KB of the payload with the builtin and starts `cat` only for a longer
# one: a byte-by-byte `read` costs about 4.5 ms per KB, and `$(</dev/stdin)` fails under Git Bash on Windows
# (ww3d/playbook#488). Step 1 then decides on the raw payload with bash builtins alone and exits for
# a call that holds no verb; only a call that might end a process pays for the jq start.
#
# Stdin:  the PreToolUse event JSON ({ tool_name, tool_input.command, ... }).
# Stdout: only when blocking - hookSpecificOutput with permissionDecision.

set -euo pipefail
set -f # no pathname expansion: a `*` in the command text is data, never a file list

# Test hook: with GUARD_KILL_TRACE=<file> the run leaves how often the statement pattern ran and over how
# many characters, so the tests count the work instead of timing it.
trace_runs=0 trace_chars=0
if [ -n "${GUARD_KILL_TRACE:-}" ]; then
  trap '{ printf "runs=%s chars=%s\n" "$trace_runs" "$trace_chars" >"$GUARD_KILL_TRACE"; } 2>/dev/null || :' EXIT
fi

# shellcheck source=SCRIPTDIR/lib/pb-copy.sh
if . "${BASH_SOURCE[0]%/*}/lib/pb-copy.sh" 2>/dev/null; then pb_copy_if_missing || true; fi
# shellcheck source=SCRIPTDIR/lib/stdin.sh
. "${BASH_SOURCE[0]%/*}/lib/stdin.sh" 2>/dev/null || read_hook_payload() { hook_input=""; [ -t 0 ] || hook_input="$(cat)" || true; }
read_hook_payload
input="$hook_input"

tool_re='"tool_name"[[:space:]]*:[[:space:]]*"(Bash|PowerShell)"'
[[ $input =~ $tool_re ]] || exit 0
tool="${BASH_REMATCH[1]}"

# --- step 0: a build or test run cut off with `&` (ww3d/playbook#652) --------
# `rc run`, build.ps1, test.ps1, `dotnet build` and `dotnet test` end with the session or the container when
# a background `&` cuts them off (`x &`, `( x; y ) &`, `x & wait`, `{ x; } &`): the run and its result are
# lost. The tool's `run_in_background` keeps it and notifies. Deny with that way out; every other `&` (`a && b`,
# `2>&1`, `&>`, a `&` inside quotes, a `&` after other commands) passes. Switch PLAYBOOK_BG_RUN_GUARD=off. Raw
# payload first (builtins only), jq and awk only for a hit; no jq, no awk, no answer or any doubt: the call passes.
if [ "${PLAYBOOK_BG_RUN_GUARD:-on}" != off ] && [[ $input == *'&'* ]]; then
  shopt -s nocasematch
  bg_hint_re='rc[[:space:]]+run|build\.ps1|test\.ps1|dotnet[[:space:]]+(build|test)'
  if [[ $input =~ $bg_hint_re ]] && command -v jq >/dev/null 2>&1; then
    bg_cmd="$(jq -j '.tool_input.command // ""' <<<"$input" 2>/dev/null || true)"
    # lib/bg-run.awk reads the text: here-document bodies and comments are data (a body read by a shell stays
    # code), a `&` cuts off the unit before it, a group included. No awk or no answer: the call passes.
    if command -v awk >/dev/null 2>&1; then
      bg_tmo=()
      if command -v timeout >/dev/null 2>&1; then bg_tmo=(timeout 10); fi
      bg_hit="$(printf '%s' "$bg_cmd" | LC_ALL=C "${bg_tmo[@]}" awk -f "${BASH_SOURCE[0]%/*}/lib/bg-run.awk" 2>/dev/null)" || bg_hit=""
    else
      bg_hit=""
    fi
    if [ "$bg_hit" = HIT ]; then
      shopt -u nocasematch
      jq -cn '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny",
        permissionDecisionReason: "A build or test run (rc run, build.ps1, test.ps1, dotnet build/test) cut off with & ends with the session or the container: the run and its result are lost. Start it with the tool'"'"'s run_in_background parameter (Bash and PowerShell) and wait for its notification; a web session does not rest meanwhile but reads the log in short foreground calls until the run ends (ww3d/playbook#652)."}}' || true
      exit 0
    fi
  fi
  shopt -u nocasematch
fi

# --- step 1: can this payload hold a verb at all? ---------------------------
# Raw JSON, case-insensitive. A false positive costs the jq start, a false negative
# is impossible for a verb written in clear text; an encoded command is caught by its
# flag plus a base64 run. "skills" (as in .claude/skills/) is not "kill": the word must
# not follow an "s", except as `pskill`, `tskill` and the standalone command `skill`.
shopt -s nocasematch
hint_re='([^s]|^)kill|(ps|ts)kill|stop-process|spps|wmic|terminate|win32_process|(^|[^a-z0-9/_.-])skill([[:space:]]|[^ -~])|-e(nc[a-z]*|c)?([[:space:]]|[^ -~])+[a-z0-9+/=]{8,}'
[[ $input =~ $hint_re ]] || exit 0
shopt -u nocasematch

command -v jq >/dev/null 2>&1 || exit 0
cmd="$(jq -j '.tool_input.command // ""' <<<"$input" 2>/dev/null || true)"
[ -n "$cmd" ] || exit 0

# Blanks beyond ASCII part words in PowerShell, in bash only by locale: read as a space in every locale, by
# their UTF-8 bytes (U+0085, U+00A0, U+1680, U+2000-200A, U+2028, U+2029, U+202F, U+205F, U+3000).
wide=($'\xc2\x85' $'\xc2\xa0' $'\xe1\x9a\x80' $'\xe2\x80\x80' $'\xe2\x80\x81' $'\xe2\x80\x82' $'\xe2\x80\x83'
  $'\xe2\x80\x84' $'\xe2\x80\x85' $'\xe2\x80\x86' $'\xe2\x80\x87' $'\xe2\x80\x88' $'\xe2\x80\x89' $'\xe2\x80\x8a'
  $'\xe2\x80\xa8' $'\xe2\x80\xa9' $'\xe2\x80\xaf' $'\xe2\x81\x9f' $'\xe3\x80\x80')
spaced() { # text -> global plain, every wide blank a space
  plain="$1"; local b
  for b in "${wide[@]}"; do
    [[ $plain != *"$b"* ]] || plain="${plain//"$b"/ }"
  done
}
spaced "$cmd"; cmd="$plain"

deny_with() { # reason -> the deny answer, then exit 0
  jq -cn --arg r "$1" '{
    hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: $r
    }
  }' || true
  exit 0
}
session_id() { # -> global sid, the session of the payload ("" when it has none or an odd one)
  [ -z "${sid+x}" ] || return 0
  sid="$(jq -r '.session_id // ""' <<<"$input" 2>/dev/null || true)"
  [[ $sid =~ ^[A-Za-z0-9_-]+$ ]] || sid=""
}
# A session never grants its own ending (ww3d/playbook#516): grant-kill.sh refuses it too.
if [[ $cmd == *grant-kill* ]]; then
  session_id
  var_alt='\$\{?claude_code_session_id([^a-z0-9_]|$)'
  self_re="--session(=|[[:space:]]+)[\"']?(${var_alt}${sid:+|${sid,,}([^a-z0-9_-]|\$)})"
  if [[ ${cmd,,} =~ $self_re ]]; then
    deny_with "Core rule K5: a session never grants the ending of a process to itself. grant-kill.sh is run by the orchestrator for another session's request, never with this session's own id (--session)."
  fi
fi

# --- step 2: normalise the text -----------------------------------------------
# Lower case; quoted arguments blanked of their separators; one space kind, newlines as
# `;`; the flags that introduce nested code as separators, so the verb behind them stands at
# a command position.
t="${cmd,,}"

# Text the shell does not run: the heredoc recognition lives in lib/heredoc-kill.sh. Where it cannot be loaded, no body
# is stripped and every quoted span keeps its words (a false block rather than a missed kill).
# shellcheck source=SCRIPTDIR/lib/heredoc-kill.sh
. "${BASH_SOURCE[0]%/*}/lib/heredoc-kill.sh" 2>/dev/null || { strip_kill_heredocs() { hd_out="$1"; }; strip_herestrings() { hd_out="$1"; }; subst_only() { sub_out="$1"; }; }
if [ "$tool" = Bash ]; then strip_kill_heredocs "$t"; else strip_herestrings "$t"; fi
t="$hd_out"
# A backslash-escaped double quote (`powershell -Command "... \"x\" ..."`) does not close a span: it is set
# aside as \x01 while the quotes are masked and restored after. An escaped backslash (`"C:\\"`) goes first
# (\x02), so the quote behind it still closes the span.
t="${t//\\\\/$'\x02'}"
t="${t//\\\"/$'\x01'}"
# cmd's `for ... %a in (...) do taskkill`, every loop of the call: the quotes of its header close no span of
# the outer command, and what follows `do` is a command of its own.
for_re='for([[:space:]]+(/[dflr]|"[^"]*"|[^[:space:]"%&|;]+))*[[:space:]]+%+~?[a-z][[:space:]]+in[[:space:]]*\('
do_re='\)[[:space:]]*do([[:space:]]+@?|@|[[:space:]]*\()'
opened=""
while [[ $t =~ $for_re ]]; do
  m="${BASH_REMATCH[0]}"; before="${t%%"$m"*}"; rest="${t#*"$m"}"
  [[ $rest =~ $do_re ]] || break
  end="${BASH_REMATCH[0]}"; loop="${m}${rest%%"$end"*}"
  opened+="${before}${loop//\"/ }) ; "; t="${rest#*"$end"}"
done
t="${opened}${t}"

# Blank the separators and spaces inside a quoted span, so no word in it reaches a command
# position. Left alone: the span after a code flag or `ssh <host>`, the substitutions (`$(`, backtick) of a
# double-quoted span, and an unterminated quote.
# The options of `env` before `-S`: a switch, or `-u`/`-C`/`--unset`/`--chdir` with its value (the text is lower case).
env_opts='([[:space:]]+(-[uc]|--unset|--chdir)[[:space:]]+[^[:space:];|&]+|[[:space:]]+-[^[:space:];|&]+)*'
mask_quotes() { # text -> global masked
  local rest="$1" out="" pre q body span len
  # A `}` inside ${...//...} would end the expansion: hence the variable. A backtick left in a span reaching
  # here would stand as a separator, though no shell runs it there.
  local blank='[[:space:];|&(){}`]'
  local code_re='(^|[[:space:]])(-[a-z]*c|-command|-e|//?c|//?k|eval)[[:space:]]*$'
  # A search tool's `-e`/`-E` (lower case here) takes a pattern, which is data - up to the end of its command.
  local nl=$'\n'
  # shellcheck disable=SC2016 # a backtick is matched as text
  local search_re='(^|[[:space:];|&(`])([^[:space:];|&]*[/\])?(grep|egrep|fgrep|rg|jq|select-string|sls)[^;|&(){}`'"${nl}"']*$'
  local ssh_re='(^|[[:space:]])([^[:space:]]*[/\])?ssh([[:space:]]+-[a-z]+([[:space:]]+[^[:space:]-][^[:space:]]*)?)*[[:space:]]+[^[:space:]]+[[:space:]]*$'
  # `watch '...'` and `env -S '...'` run their quoted argument as a command line, as `ssh host '...'` does.
  local watch_re='(^|[[:space:]])([^[:space:]]*[/\])?watch([[:space:]]+-[^[:space:]]+([[:space:]]+[^[:space:]-][^[:space:]]*)?)*[[:space:]]*$'
  local envs_re="(^|[[:space:]])([^[:space:]]*[/\\])?env${env_opts}[[:space:]]+(-[a-z]*s|--split-string=?)[[:space:]]*\$"
  while :; do
    pre="${rest%%[\"\']*}"
    if [ "$pre" = "$rest" ]; then out+="$rest"; break; fi
    q="${rest:${#pre}:1}"
    body="${rest:${#pre}+1}"
    span="${body%%"$q"*}"
    if [ "$span" = "$body" ]; then out+="$rest"; break; fi
    len=${#span}
    out+="$pre"
    # shellcheck disable=SC2016 # `$(` and a backtick are searched for as text
    if [[ ( $out =~ $code_re && ! $out =~ $search_re ) || $out =~ $ssh_re || $out =~ $watch_re || $out =~ $envs_re ]]; then
      out+="${q}${span}${q}"
    elif [ "$q" = '"' ] && [[ $span == *'$('* || $span == *'`'* ]]; then
      subst_only "$span"; out+="${q}${sub_out}${q}"
    else
      out+="${q}${span//$blank/_}${q}"
    fi
    rest="${body:len+1}"
  done
  masked="$out"
}
mask_quotes "$t"
t="${masked//$'\x01'/\"}"
# Quoted, so every bash version puts both backslashes back.
bs=\\\\
t="${t//$'\x02'/"$bs"}"
# `env -S'kill 1'` and `env --split-string='kill 1'` glue the quote to the option: split it off, so the
# option is a word of its own and the command line behind it stands at a command position.
t="${t//--split-string=/--split-string }"
split_re="(^|[[:space:];|&(])(([^[:space:];|&]*[/\\\\])?env${env_opts}[[:space:]]+-[a-z]*s)([\"'])"
while [[ $t =~ $split_re ]]; do
  m="${BASH_REMATCH[0]}"
  t="${t/"$m"/"${m%?} ${m: -1}"}"
done
# `{}` is the placeholder of find and xargs; its brace would end the statement scan.
t="${t//\{\}/__}"
t="${t//$'\r'/ }"; t="${t//$'\t'/ }"; t="${t//$'\n'/ ; }"
t=" ${t}"

# An encoded PowerShell command hides its verbs: decode what is cheap to decode
# (UTF-16LE), and ask when it cannot be read. Eight base64 characters
# are enough for the shortest verb command, and step 1 admits the same length.
unreadable=""
enc_re='(powershell|pwsh)[^;|&]*[[:space:]]-e(nc[a-z]*|c)?[[:space:]]+([A-Za-z0-9+/=]{8,})'
shopt -s nocasematch
if [[ $cmd =~ $enc_re ]]; then
  decoded="$(printf '%s' "${BASH_REMATCH[3]}" | base64 -d 2>/dev/null | iconv -c -f UTF-16LE -t UTF-8 2>/dev/null | tr -d '\000' 2>/dev/null || true)"
  if [ -n "$decoded" ]; then
    spaced "$decoded"; decoded="${plain,,}"
    t+=" ; ${decoded//$'\n'/ ; }"
  else
    unreadable="an encoded PowerShell command the guard cannot decode"
  fi
fi
shopt -u nocasematch

# `-c` introduces code for a shell (`bash -c`), but `ionice -c 3`, `taskset -c 0` and `env -C /` (the text is
# lower case) carry a value: those are renamed first, so the verb behind them keeps its command position.
valopt_re='(^|[[:space:];|&(])(ionice|env|taskset)(([[:space:]]+-[^[:space:];|&]+([[:space:]]+[^[:space:];|&-][^[:space:];|&]*)?)*)[[:space:]]+-c[[:space:]]'
while [[ $t =~ $valopt_re ]]; do
  m="${BASH_REMATCH[0]}"
  t="${t/"$m"/"${m%-c }--c-value "}"
done
for w in -command -lc -c /c /k //c //k; do t="${t// $w / ; }"; done

# --- step 3: classify every verb occurrence -------------------------------
# Result: `named` (targets by number), `denies` / `asks` (reasons).
named=(); denies=(); asks=(); vars=()
[ -z "$unreadable" ] || asks+=("$unreadable")

# A process list in the call (Get-Process, a CIM/WMI query on processes) means a target held in a variable
# or an object comes from a filter, not from a number the session knows: that ending is broad.
list_src=0
list_re='(^|[^a-z0-9_-])(get-process|gps)([^a-z0-9_-]|$)|(get-ciminstance|gcim|get-wmiobject|gwmi)[^;|&]*process'
if [[ $t =~ $list_re ]]; then list_src=1; fi
at_run_time() { # reason: a target only known when the command runs, each once
  local v
  for v in ${vars[@]+"${vars[@]}"}; do [ "$v" != "$1" ] || return 0; done
  vars+=("$1")
}
# shellcheck disable=SC2016 # `$`, `(` and the backtick are matched as text
note_target() { # verb word: noted where the number is not written out
  if [[ $2 == '$'* && $2 != *'$('* ]]; then at_run_time "$1 of a target held in a variable ($2)"
  elif [[ $2 == *'$'* || $2 == *'('* || $2 == *'`'* || $2 =~ %[^%]+% ]]; then at_run_time "$1 of a target only known at run time ($2)"; fi
}
note_backticks() { # verb args: command substitution the tokens no longer show
  [[ $2 != *'`'* ]] || at_run_time "$1 of a target only known at run time (backticks)"
}
# A pipeline or a file that hands the targets over as values.
value_re='(^|[;&({])[[:space:]]*((echo|printf|cat|head|tail|get-content|gc|type|write-output)[[:space:]]|\$[a-z({])[^;&]*\|'
xargs_re='xargs[^;|&]*([[:space:]]-a[[:space:]]|--arg-file|<)'
value_fed=0
if [[ $t =~ $value_re || $t =~ $xargs_re ]]; then value_fed=1; fi
ask_var() { # reason: a target the guard cannot read
  at_run_time "$1"
  if [ "$list_src" = 1 ]; then denies+=("$1, taken from a process list (targets chosen by a filter)"); else asks+=("$1"); fi
}

# Tokens of an argument string: quotes dropped, a leading `//` (Git Bash spelling of `/`) folded.
tokenize() { # args -> global tok
  local a="${1//[\"\'\`]/}" x
  tok=()
  for x in $a; do
    case "$x" in //*) x="${x#/}" ;; esac
    tok+=("$x")
  done
}

classify_kill() { # verb pipeline args
  local verb="$1" piped="$2" tk skip=0 seen=0 sig=0 count=0 found=() broad=""
  if [ "$piped" = 1 ]; then denies+=("'${verb}' fed by a pipeline (targets chosen by pattern)"); return; fi
  tokenize "$3"
  for tk in ${tok[@]+"${tok[@]}"}; do
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    # The first dash word is the signal; a second one made of digits is a negative PID.
    if [ "$seen" = 0 ] && [[ $tk == -* ]] && { [ "$sig" = 0 ] || ! [[ $tk =~ ^-([0-9]+$|\$) ]]; }; then
      case "$tk" in
        -l*|-0) return ;;       # list signals / existence check: ends nothing
        -s|-n) skip=1 ;;
      esac
      sig=1
      continue
    fi
    seen=1
    # Every target is noted; the first broad one is the reason, the rest is only read for that.
    note_target "$verb" "$tk"
    [ -z "$broad" ] || continue
    # shellcheck disable=SC2016 # `$(` is searched for as text
    if [[ $tk == -* ]]; then broad="kill of a process group (${tk})"
    elif [[ $tk == *'$('* || $tk == '('* ]]; then broad="kill of a computed target list (${tk})"
    elif [ "$tk" = 0 ]; then broad="kill of a process group (0)"
    elif [[ $tk == *[\*\?]* ]]; then broad="kill by pattern (${tk})"; fi
    [ -z "$broad" ] || continue
    count=$((count + 1))
    if [[ $tk == '$'* ]]; then ask_var "kill of a target held in a variable (${tk})"; continue; fi
    # pskill and tskill take a name as well as a number; `\\host` names the machine.
    if [[ $verb == @(pskill|tskill) ]]; then
      if [[ $tk == \\* ]]; then count=$((count - 1)); continue; fi
      if ! [[ $tk =~ ^[0-9]+$ ]]; then denies+=("ending by name (${verb} ${tk})"); continue; fi
    fi
    found+=("${verb} ${tk}")
  done
  note_backticks "$verb" "$3"
  # `kill -$pgid` alone reads as a signal, yet no other target is there.
  if [ "$seen" = 0 ]; then for tk in ${tok[@]+"${tok[@]}"}; do note_target "$verb" "$tk"; done; fi
  if [ -n "$broad" ]; then denies+=("$broad"); return; fi
  if [ "$count" = 0 ]; then asks+=("'${verb}' without a readable target"); return; fi
  named+=(${found[@]+"${found[@]}"})
}

classify_taskkill() { # args
  local tk i=0 count=0 target="" n
  note_backticks taskkill "$1"
  tokenize "$1"
  n=${#tok[@]}
  while [ "$i" -lt "$n" ]; do
    tk="${tok[$i]}"
    case "$tk" in
      /fi|-fi) denies+=("taskkill by filter (/FI)"); return ;;
      /pid|-pid|/im|-im)
        i=$((i + 1)); target="${tok[$i]:-}"
        if [[ $target == *[\*\?]* ]]; then denies+=("taskkill by pattern (${target})"); return; fi
        count=$((count + 1))
        # cmd writes a variable as `%name%` or, in a loop, `%%a`.
        if [[ $tk != ?im ]]; then
          if [[ $target == *%* ]]; then at_run_time "taskkill of a target only known at run time (${target})"
          else note_target taskkill "$target"; fi
        fi
        case "$tk" in
          /im|-im) denies+=("ending by name (taskkill ${target})") ;;
          *)
            # shellcheck disable=SC2016 # `$` is matched as text
            if [[ $target == '$'* ]]; then ask_var "taskkill of a target held in a variable (${target})"
            else named+=("taskkill pid ${target}"); fi ;;
        esac ;;
      /s|/u|/p|-s|-u|-p) i=$((i + 1)) ;;
    esac
    i=$((i + 1))
  done
  if [ "$count" = 0 ]; then asks+=("taskkill without a readable target"); fi
}

classify_stop_process() { # verb pipeline args
  local verb="$1" tk i=0 n count=0 val kind v parts
  if [ "$2" = 1 ]; then denies+=("${verb} fed by a pipeline (targets chosen by pattern)"); return; fi
  tokenize "$3"
  n=${#tok[@]}
  while [ "$i" -lt "$n" ]; do
    tk="${tok[$i]}"; val=""; kind=id
    case "$tk" in
      -id|-i)
        i=$((i + 1)); val="${tok[$i]:-}" ;;
      -name|-n|-processname)
        kind=name; i=$((i + 1)); val="${tok[$i]:-}" ;;
      -id:*) val="${tk#*:}" ;;
      -name:*|-processname:*) kind=name; val="${tk#*:}" ;;
      -inputobject|-in|-inputobject:*) ask_var "${verb} of an object the guard cannot read"; return ;;
      -*:*) ;;                     # `-ErrorAction:Stop` carries its value
      # The common value parameters consume their value (`-ErrorAction Stop`), by alias or by any prefix PowerShell
      # reads as theirs (`-ErrorAct`).
      -errora*|-ea|-warninga*|-wa|-informationa*|-infa|-pr*|-errorv*|-ev|-warningv*|-wv|\
      -informationv*|-iv|-outv*|-ov|-outb*|-ob|-pi*|-pv)
        i=$((i + 1)) ;;
      -*) ;;                       # -Force, -PassThru, -WhatIf, -Confirm...
      *) val="$tk" ;;              # positional: the Id
    esac
    if [ -n "$val" ]; then
      count=$((count + 1))
      if [ "$kind" != name ]; then
        IFS=, read -ra parts <<<"$val"
        for v in "${parts[@]}"; do [ -z "$v" ] || note_target "$verb" "$v"; done
      fi
      # shellcheck disable=SC2016 # `$(` and `$` are matched as text, not expanded
      case "$val" in
        '$('*|'('*) denies+=("${verb} of a computed target list"); return ;;
        *[\*\?\[]*) denies+=("${verb} by pattern (${val})"); return ;;
      esac
      if [ "$kind" = name ]; then
        # shellcheck disable=SC2016 # `$` is matched as text
        if [[ $val == '$'* ]]; then denies+=("${verb} by a name held in a variable (${val})")
        else denies+=("ending by name (${verb} ${val})"); fi
      else
        IFS=, read -ra parts <<<"$val"
        for v in "${parts[@]}"; do
          # shellcheck disable=SC2016 # `$` is matched as text
          if [[ $v == '$'* ]]; then ask_var "${verb} of a target held in a variable (${v})"
          elif [[ $v =~ ^[0-9]+$ ]]; then named+=("${verb} ${v}")
          else asks+=("${verb} without a readable target (${v})"); fi
        done
      fi
    fi
    i=$((i + 1))
  done
  if [ "$count" = 0 ]; then asks+=("${verb} without a readable target"); fi
}

classify_wmic() { # args
  local a="${1//[\"\'\`]/}"
  case "$a" in
    *process*delete*|*process*terminate*) ;;
    *) return ;;                 # wmic reading something else ends nothing
  esac
  if [[ $a =~ (^|[^a-z0-9_])processid=([0-9]+)([^0-9]|$) && $a != *like* && $a != *%* ]]; then
    named+=("wmic process ${BASH_REMATCH[2]}")
  else
    denies+=("wmic process delete/terminate by condition")
  fi
}

classify_byname() { # verb args: pkill, killall, skill end every process of a name: always a deny
  local verb="$1" tk skip=0 count=0 target="" sel="" flags c val i
  tokenize "$2"
  for tk in ${tok[@]+"${tok[@]}"}; do
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    # shellcheck disable=SC2016 # `$(` and `$` are matched as text, not expanded
    case "$tk" in
      -l|--list) return ;;       # lists signal names: ends nothing
      -f|-r|--full|--regexp) denies+=("'${verb}' matches the full command line or a regular expression"); return ;;
      # A selector (user, group, parent, session, terminal) picks processes without a name; with no
      # name beside it, it ends every process it matches. The text is lower case: `-P` reads `-p`.
      # `killall -s` is a signal, not a selector; `-y` and `--signal` take a value too.
      -s) skip=1; [ "$verb" = killall ] || sel="$tk" ;;
      -u|-g|-p|-t|--user|--uid|--euid|--group|--pgroup|--parent|--session|--terminal) skip=1; sel="$tk" ;;
      -y|--signal|--pidfile) skip=1 ;;
      # A selector with its value attached (`--uid=5`).
      --user=*|--uid=*|--euid=*|--group=*|--pgroup=*|--parent=*|--session=*|--terminal=*) sel="${tk%%=*}" ;;
      --*|-[0-9]*) ;;            # a long flag or a numeric signal
      # A signal name (`-hup`, `-quit`, `-sigterm`) is not a bundle of flags.
      -hup|-int|-quit|-ill|-trap|-abrt|-bus|-fpe|-kill|-usr1|-segv|-usr2|-pipe|-alrm|-term|-chld|-cont|-stop|\
-tstp|-ttin|-ttou|-urg|-xcpu|-xfsz|-vtalrm|-prof|-winch|-io|-pwr|-sys|-sig*) ;;
      # Bundled short flags (`-fu me`, `-u5`, `-uroot`): read letter by letter. A selector letter
      # takes the rest of the token as its value, or the next token when nothing follows it.
      -??*)
        flags="${tk#-}"
        for ((i = 0; i < ${#flags}; i++)); do
          c="${flags:i:1}"; val="${flags:i+1}"
          case "$c" in
            f|r) denies+=("'${verb}' matches the full command line or a regular expression"); return ;;
            u|g|p|t) sel="-${c}"; [ -n "$val" ] || skip=1; break ;;
            s) if [ "$verb" != killall ]; then sel="-s"; fi; [ -n "$val" ] || skip=1; break ;;
            y) [ -n "$val" ] || skip=1; break ;;
          esac
        done ;;
      -*) ;;                     # a signal or a flag
      *'$('*|'('*) denies+=("'${verb}' of a computed name list (${tk})"); return ;;
      '$'*) denies+=("'${verb}' of a name held in a variable (${tk})"); return ;;
      *[\*\?\[]*) denies+=("'${verb}' by pattern (${tk})"); return ;;
      *) count=$((count + 1)); target="$tk" ;;
    esac
  done
  case "$count" in
    0) if [ -n "$sel" ]; then
         denies+=("'${verb}' by selector (${sel}) without a name: ends every process it matches")
       else
         asks+=("'${verb}' without a readable name")
       fi ;;
    1) denies+=("ending by name (${verb} ${target})") ;;
    *) denies+=("'${verb}' of ${count} names in one command") ;;
  esac
}

# The prefix of a verb: keywords, and wrappers with their options (`sudo -u x`, `timeout 5`,
# `xargs -n 1`). A quote right after the prefix opens the code a flag or keyword introduced.
sep_re='(^|;|&&|&|\|\||\||\(|\{|`)'
opt_re='([[:space:]]+-[^[:space:];|&]+([[:space:]]+[^[:space:];|&-][^[:space:];|&]*)?)*'
# A path may stand before a wrapper as well as before the verb (`/usr/bin/env kill 5`, `\kill`),
# and `.exe` after the verb.
path_re='([^[:space:];|&(){}"'"'"'`]*[/\\])?'
wrap_re='(sudo|doas|busybox|xargs|timeout|nice|ionice|stdbuf|setsid|env|nohup|exec|time|command|builtin|start|eval|watch|chrt|taskset|runuser|systemd-run|then|do|else|elif|!)'
one_re="${path_re}${wrap_re}${opt_re}([[:space:]]+[0-9][0-9a-fx.]*[smhd]?)?[[:space:]]+[\"']?"
# `ssh host`, `flock file`: a wrapper whose first plain word is no command.
ssh_one_re="${path_re}(ssh|flock)${opt_re}[[:space:]]+[^[:space:];|&-][^[:space:];|&]*[[:space:]]+[\"']?"
# An environment assignment before a command (`FOO=1 kill 5`) is part of the prefix too.
assign_re="[a-z_][a-z0-9_]*=[^[:space:];|&]*[[:space:]]+"
# `find ... -exec kill {} \;` hands the verb the names find chose.
find_re="${path_re}find[[:space:]]+[^;|&]*[[:space:]]-exec(dir)?[[:space:]]+"
verbs='taskkill|killall|pkill|pskill|tskill|xkill|skill|kill|stop-process|spps|wmic'
re="${sep_re}[[:space:]]*[\"']?[[:space:]]*(${one_re}|${ssh_one_re}|${assign_re}|${find_re})*${path_re}(${verbs})(\.exe)?([[:space:]]|\$|[;|&)\"'\`])"
verb_re="(${verbs})(\.exe)?(.?)\$"
# The full pattern is slow on a long text (seconds for a 50 KB heredoc), so each verb word is
# found with a plain scan and only its own statement - from the separator before it - is matched.
anchored_re="^[^;|&({\`]?${re}"
verb_any="(${verbs})"
# The statement runs from the separator before the word, across words skipped earlier too. The text
# already passed is not rebuilt per word: `st_stmt` (its last statement) and `st_head` (the two characters
# before that statement) carry over, so the scan stays linear in the number of verb words.
st_stmt="" st_head="" st_tail="" st_dead=0
advance() { # appended text -> updates st_stmt, st_head, st_tail
  local x="$1" last all
  all="${st_tail}${x}"
  if [[ $x == *[\;\|\&\(\{\`]* ]]; then
    last="${x##*[;|&(\{\`]}"
    st_head="${st_tail}${x%"$last"}"; st_head="${st_head: -2}"
    # Two separators that form no operator (`;;`, `&;`): only the last one opens the statement.
    # `|&` pipes stderr along, so it reads as `|`.
    case "$st_head" in
      '&&'|'||') ;;
      '|&') st_head='|' ;;
      [\;\|\&\(\{\`][\;\|\&\(\{\`]) st_head="${st_head: -1}" ;;
    esac
    st_stmt="$last"; st_dead=0
  else
    st_stmt+="$x"
  fi
  st_tail="${all: -2}"
}
# What ends the arguments of a verb: a separator, a closing bracket or the brace that closes a script block
# (`& { Stop-Process -Id 5 }`); the brace is no target.
stmt_end='[;|&)}]'
rest="$t"
while [[ $rest =~ $verb_any ]]; do
  word="${BASH_REMATCH[0]}"
  pre="${rest%%"$word"*}"
  after_word="${rest:${#pre}+${#word}}"
  advance "$pre"
  # The window of a verb word reaches to the end of its statement, so a failed match means no verb of
  # this statement stands at a command position (one that did would have matched here): the later verb
  # words of it (`echo /tmp/kill-1 /tmp/kill-2 ...`) skip the pattern. That keeps the scan linear.
  if [ "$st_dead" = 1 ]; then advance "$word"; rest="$after_word"; continue; fi
  stmt_len=$(( ${#st_head} + ${#st_stmt} + ${#word} ))
  # Only the statement up to its first separator (and that one character) is matched, not the whole rest.
  # shellcheck disable=SC2295 # $stmt_end is a pattern on purpose
  seg="${after_word%%$stmt_end*}"
  if [ "$seg" != "$after_word" ]; then seg="${seg}${after_word:${#seg}:1}"; fi
  window="${st_head}${st_stmt}${word}${seg}"
  advance "$word"
  trace_runs=$((trace_runs + 1)); trace_chars=$((trace_chars + ${#window}))
  if ! [[ $window =~ $anchored_re ]]; then
    # The window stops at `)`; a `)` in the rest of the statement hides what follows it from this match.
    [[ $seg == *')' ]] || st_dead=1
    rest="$after_word"; continue
  fi
  full="${BASH_REMATCH[0]}"; lead="${BASH_REMATCH[1]}"
  [[ $full =~ $verb_re ]] || break
  verb="${BASH_REMATCH[1]}"; tail_ch="${BASH_REMATCH[3]}"
  after="${window#"$full"}"
  extra="${full:stmt_len}"
  piped=0; { [ "$lead" = "|" ] || [[ $full == *xargs* || $full == *" -exec"* ]]; } && piped=1
  args=""
  # shellcheck disable=SC2295 # $stmt_end is a pattern on purpose
  case "$tail_ch" in
    ' '|'') args="${after%%$stmt_end*}"; rest="${after_word:${#extra}+${#args}}"; advance "${extra}${args}" ;;
    # Nothing behind the word: a negative offset would keep only the last character and hide later verbs.
    *) rest="${after_word:${#extra} > 0 ? ${#extra} - 1 : 0}"; advance "${extra%?}" ;;
  esac
  if [ "$piped" = 1 ] && [ "$value_fed" = 1 ] && [[ $verb == @(kill|pskill|tskill|taskkill|stop-process|spps) ]]; then
    at_run_time "${verb} fed by a value only known at run time"
  fi
  case "$verb" in
    killall|pkill|skill) classify_byname "$verb" "$args" ;;
    xkill) asks+=("xkill (ends the window you click)") ;;
    kill) classify_kill "$verb" "$piped" "$args" ;;
    pskill|tskill) classify_kill "$verb" "$piped" "$args" ;;
    taskkill) classify_taskkill "$args" ;;
    stop-process|spps) classify_stop_process "$verb" "$piped" "$args" ;;
    wmic) classify_wmic "$args" ;;
  esac
done

# A CIM / WMI query ended by Terminate, or removed where it reads Win32_Process:
# a filter on one process id is a target by number, every other query
# picks by name, command line or nothing at all.
cim_end_re='invoke-(cim|wmi)method[^;|&]*terminate|\.terminate\('
# An object path (`Win32_Process.Handle='5'`) names the instance without a query.
cim_obj_re='win32_process(\.handle)?[ _]*='
cim_path_re="${cim_obj_re}"'[ _]*["'\'']*([0-9]+)([^0-9]|$)'
cim_src_re="get-ciminstance|gcim|get-wmiobject|gwmi|-query|${cim_obj_re}"
cim_rm_re='(^|[^a-z0-9_-])(remove-wmiobject|remove-ciminstance|rwmi|rcim)([^a-z0-9_-]|$)'
cim_flt_re='-(filter|query)[[:space:]]+("[^"]*"|[^[:space:];|&)]+)'
cim_pid_re='(^|[^a-z0-9_])(processid|handle)[[:space:]]*=[[:space:]]*([0-9]+)([^0-9]|$)'
cim_mix_re='like|[ _](or|and)[ _]'
cim_done=0
cim_removed=0
[[ $t == *win32_process* && $t =~ $cim_rm_re ]] && cim_removed=1
[[ $t =~ $cim_obj_re && $t == *".delete("* ]] && cim_removed=1
if [[ $t =~ $cim_src_re ]] && { [[ $t =~ $cim_end_re ]] || [ "$cim_removed" = 1 ]; }; then
  cim_done=1; cim_pid=""
  if [[ $t =~ $cim_flt_re ]]; then
    cim_flt="${BASH_REMATCH[2]}"
    if ! [[ $cim_flt =~ $cim_mix_re ]] && [[ $cim_flt =~ $cim_pid_re ]]; then cim_pid="${BASH_REMATCH[3]}"; fi
  elif [[ $t =~ $cim_path_re ]]; then
    # One instance only: a second path leaves the call without one number.
    cim_pid="${BASH_REMATCH[2]}"
    if [[ ${t#*"${BASH_REMATCH[0]}"} =~ $cim_obj_re ]]; then cim_pid=""; fi
  fi
  if [ -n "$cim_pid" ]; then
    named+=("cim process ${cim_pid}")
  else
    denies+=("a CIM/WMI query ended by Terminate, chosen by a filter other than one process id")
  fi
fi

# Ending written as a method call in code run inline (python -c, node -e, pwsh).
if [ "${#named[@]}${#denies[@]}${#asks[@]}" = "000" ] || [ "$list_src" = 1 ]; then
  code_re='\.(kill|terminate)\(|os\.killpg?|invoke-cimmethod[^;|&]*terminate'
  # The CIM branch above judged its own Terminate; only a kill call beside it is left to find.
  if [ "$cim_done" = 1 ]; then code_re='\.kill\(|os\.killpg?'; fi
  if [[ $t =~ $code_re ]]; then ask_var "a process-ending call in inline code (${BASH_REMATCH[0]})"; fi
fi

# A query's filter inside double quotes is blanked in the searched text, so the command is read as well.
filter_re='(processid|handle)[[:space:]]*=[[:space:]]*[\\"'\''+ _]*[$%(`]'
if [ "${#denies[@]}" -gt 0 ] && [[ $t =~ $filter_re || ${cmd,,} =~ $filter_re ]]; then
  at_run_time "a query for a process id only known at run time"
fi

# --- step 3b: the session's own processes pass -------------------------------
# An ending by number of a process this session started - a descendant of its Claude Code process - or of one that
# no longer exists ends nothing foreign and needs no yes (ww3d/playbook#511). Only a call that would be denied pays for
# the walk. GUARD_KILL_ROOT_PID is the tests' hook: the session's process, or `none` for no walk.
tree_root="${GUARD_KILL_ROOT_PID:-}"
# Web session (ww3d/playbook#712): the container holds only this session's processes. Besides own, gone and
# foreign:<start> the verdict locked marks the session's Claude process and its ancestors.
web=0 web_arg=()
if [ "${CLAUDE_CODE_REMOTE:-}" = true ]; then web=1; web_arg=(-Web); fi
linux_verdicts() { # pid... -> global verdicts; 1 when the tree cannot be read
  local root="$tree_root" p cur start args i v locked=" "
  linux_stat $$ || return 1
  if [ -z "$root" ]; then
    cur=$$
    for ((i = 0; i < 64; i++)); do
      read -r v 2>/dev/null <"/proc/$cur/comm" || return 1
      args="$(tr '\0' ' ' 2>/dev/null <"/proc/$cur/cmdline" || true)"
      if [ "$v" = claude ] || [[ $args == *@anthropic-ai/claude-code* ]]; then root="$cur"; break; fi
      linux_stat "$cur" || return 1
      [ "$ls_ppid" -gt 0 ] || return 1
      cur="$ls_ppid"
    done
    [ -n "$root" ] || return 1
  fi
  linux_stat "$root" || return 1
  if [ "$web" = 1 ]; then
    locked=" $root "; start="$ls_start"
    for ((i = 0; i < 64; i++)); do
      [ "$ls_ppid" -gt 0 ] || break
      cur="$ls_ppid"
      linux_stat "$cur" || break
      [ "$ls_start" -le "$start" ] || break
      locked+="$cur "; start="$ls_start"
    done
  fi
  for p in "$@"; do
    # The number of a thread signals the whole process.
    linux_whole "$p"; p="$ls_whole"
    if ! linux_stat "$p"; then verdicts+=(gone); continue; fi
    if [[ $locked == *" $p "* ]]; then verdicts+=(locked); continue; fi
    v="foreign:$ls_start"; cur="$p"; start="$ls_start"
    if [ "$p" != "$root" ]; then
      for ((i = 0; i < 64; i++)); do
        [ "$ls_ppid" -gt 0 ] || break
        cur="$ls_ppid"
        linux_stat "$cur" || break
        # A parent started after its child is a reused number, no parent.
        [ "$ls_start" -le "$start" ] || break
        if [ "$cur" = "$root" ]; then v=own; break; fi
        start="$ls_start"
      done
    fi
    verdicts+=("$v")
  done
}
tree_verdicts() { # pid... -> global verdicts (own, gone or foreign:<start> per pid); 1 when the tree cannot be read
  local self out ps=pwsh jump=""
  verdicts=()
  [ "$tree_root" != none ] || return 1
  # shellcheck source=SCRIPTDIR/lib/proc.sh
  . "${BASH_SOURCE[0]%/*}/lib/proc.sh" 2>/dev/null || return 1
  if [ -r "/proc/$$/winpid" ]; then
    # Git Bash on Windows: the process table is read once through CIM, by lib/own-tree.ps1.
    read -r self <"/proc/$$/winpid" || return 1
    msys_jumps
    command -v pwsh >/dev/null 2>&1 || ps=powershell
    command -v cygpath >/dev/null 2>&1 && command -v "$ps" >/dev/null 2>&1 || return 1
    out="$("$ps" -NoProfile -NonInteractive -ExecutionPolicy Bypass \
      -File "$(cygpath -w "${BASH_SOURCE[0]%/*}/lib/own-tree.ps1")" -Self "$self" -Target "$*" \
      ${jump:+-Jump "$jump"} ${tree_root:+-Root "$tree_root"} ${web_arg[@]+"${web_arg[@]}"} 2>/dev/null)" || return 1
    out="${out//$'\r'/}"; read -ra verdicts <<<"${out//$'\n'/ }"
  elif [ -r "/proc/$$/stat" ]; then
    linux_verdicts "$@" || return 1
  else
    return 1
  fi
  [ "${#verdicts[@]}" = "$#" ]
}

# --- step 4: the verdict ------------------------------------------------------
# A foreign target passes with a grant of the orchestrator (ww3d/playbook#516, #531): grant-kill.sh writes
# grants/<pid>-<start>-<session>.json, bound to the process start and the asking session, with an expiry.
# GUARD_KILL_DIR and GUARD_KILL_NOW are the tests' hooks: the grant folder and the clock (Unix seconds).
grant_dir="${GUARD_KILL_DIR:-$HOME/.claude/guard-kill}"
grant_pids=(); grant_starts=(); grant_why=()
grant_target() { # pid, start: one more foreign target, each once
  local k
  for k in ${grant_pids[@]+"${grant_pids[@]}"}; do [ "$k" != "$1" ] || return 0; done
  grant_pids+=("$1"); grant_starts+=("$2")
}
journal() { # jq filter, jq args... -> one line appended to the journal
  local filter="$1"; shift
  if mkdir -p "$grant_dir" 2>/dev/null; then jq -cn "$@" "$filter" >>"$grant_dir/journal.jsonl" 2>/dev/null || true; fi
}
grant_now="${GUARD_KILL_NOW:-$EPOCHSECONDS}"
retire() { # grant file, why (expired|gone): moves it to used/, with one journal line
  local name="${1##*/}" rest g
  rest="${name%.json}"; rest="${rest#*-}"; g="$grant_dir/used/${name%.json}.$2-$grant_now.json"
  mkdir -p "$grant_dir/used" 2>/dev/null && mv "$1" "$g" 2>/dev/null || return 0
  # shellcheck disable=SC2016 # a jq filter
  journal '{time: $t, action: "expire", pid: $p, start: $s, session: $sid, why: $w}' --argjson t "$grant_now" \
    --arg p "${name%%-*}" --arg s "${rest%%-*}" --arg sid "${rest#*-}" --arg w "$2"
}
retire_gone() { # pid: no process runs under it, so every grant for it is spent
  local g
  set +f; for g in "$grant_dir/grants/$1-"*.json; do [ ! -e "$g" ] || retire "$g" gone; done; set -f
}
granted=()
use_grants() { # pids with a valid grant of this session go to granted; the others' reasons to grant_why
  local i p s f g exp why others=()
  session_id
  [ -n "$sid" ] || return 0
  for ((i = 0; i < ${#grant_pids[@]}; i++)); do
    p="${grant_pids[i]}" s="${grant_starts[i]}" why=""
    f="$grant_dir/grants/$p-$s-$sid.json"
    if [ -z "$s" ]; then grant_why+=("$p: its start time could not be read"); continue; fi
    if [ -f "$f" ]; then
      exp="$(jq -r '.expires // 0' "$f" 2>/dev/null || true)"
      # A grant holds until its expiry while its process runs: one ending, however many calls it takes.
      if [[ $exp =~ ^[0-9]+$ ]] && [ "$exp" -gt "$grant_now" ]; then granted+=("$p"); continue; fi
      retire "$f" expired; why="its grant expired"
    else
      set +f
      others=("$grant_dir/grants/$p-"*.json "$grant_dir/used/$p-$s-$sid.expired-"*.json)
      set -f
      for g in "${others[@]}"; do
        [ -e "$g" ] || continue
        case "${g##*/}" in
          "$p-$s-$sid.expired-"*) why="its grant expired" ;;
          "$p-$s-"*) why="${why:-the grant is for another session}" ;;
          # Another start of this number: the process that grant was for is gone.
          *) why="${why:-the grant is for another start of this number (a reused number)}"; retire "$g" gone ;;
        esac
      done
    fi
    if [ -n "$why" ]; then
      grant_why+=("$p: $why")
      # shellcheck disable=SC2016 # a jq filter
      journal '{time: $t, action: "reject", pid: $p, start: $s, session: $sid, why: $w}' --argjson t "$grant_now" \
        --arg p "$p" --arg s "$s" --arg sid "$sid" --arg w "$why"
    fi
  done
}
is_granted() { local k; for k in ${granted[@]+"${granted[@]}"}; do [ "$k" != "$1" ] || return 0; done; return 1; }

join() { local out="" x; for x in "$@"; do out+="${out:+; }${x}"; done; printf '%s' "$out"; }

# Web session: a broad ending and a target the hook cannot read pass; only the numbers are judged below. A target
# only known at run time does not pass: the number behind it cannot be checked against the session's own chain.
if [ "$web" = 1 ]; then
  [ "${#vars[@]}" = 0 ] || deny_with "Blocked: $(join "${vars[@]}"). A number only known when the command runs cannot be checked against this session's own Claude Code process and its ancestors. Name the process by its number, or end it by name or filter (pkill, killall, Stop-Process -Name), which passes here."
  denies=(); asks=()
fi

if [ "${#denies[@]}" = 0 ] && [ "${#asks[@]}" = 0 ] && [ "${#named[@]}" -gt 0 ]; then
  tree_named=(); tree_pids=(); tree_first=(); tree_count=(); unread=()
  for x in "${named[@]}"; do
    p="${x##* }"
    # A target that is no number (`kill %1`) keeps the call denied; the numbers beside it are judged all the same.
    if ! [[ $p =~ ^[0-9]+$ ]]; then if [ "$web" = 0 ]; then unread+=("$x"); fi; continue; fi
    # `kill 007` ends process 7, and /proc knows only that name.
    p="${p#"${p%%[!0]*}"}"; p="${p:-0}"
    tree_named+=("$x"); tree_first+=("${#tree_pids[@]}"); tree_pids+=("$p"); n=1
    # Git Bash's `kill` takes the number of an MSYS process: its Windows number has to pass as well.
    if [ "$tool" = Bash ] && [[ $x == "kill "* ]] && read -r w 2>/dev/null <"/proc/$p/winpid"; then
      tree_pids+=("$w"); n=2
    fi
    tree_count+=("$n")
  done
  if [ "${#tree_named[@]}" -gt 0 ] && tree_verdicts "${tree_pids[@]}"; then
    for ((i = 0; i < ${#tree_pids[@]}; i++)); do
      case "${verdicts[i]}" in
        own|locked) ;;
        gone) retire_gone "${tree_pids[i]}" ;;
        foreign:*) if [ "$web" = 0 ]; then grant_target "${tree_pids[i]}" "${verdicts[i]#foreign:}"; fi ;;
        *) grant_target "${tree_pids[i]}" "${verdicts[i]#foreign:}" ;;
      esac
    done
    if [ "${#grant_pids[@]}" -gt 0 ]; then use_grants || true; fi
    left=()
    for ((i = 0; i < ${#tree_named[@]}; i++)); do
      for ((j = tree_first[i]; j < tree_first[i] + tree_count[i]; j++)); do
        if [ "${verdicts[j]}" = locked ]; then left+=("${tree_named[i]}"); break; fi
        if [ "$web" = 0 ] && [[ ${verdicts[j]} == foreign:* ]] && ! is_granted "${tree_pids[j]}"; then left+=("${tree_named[i]}"); break; fi
      done
    done
    if [ "${#left[@]}" = 0 ] && [ "${#unread[@]}" = 0 ]; then
      for p in ${granted[@]+"${granted[@]}"}; do
        for ((i = 0; i < ${#grant_pids[@]}; i++)); do
          [ "${grant_pids[i]}" = "$p" ] || continue
          # shellcheck disable=SC2016 # a jq filter
          journal '$g[0] + {time: $t, action: "use"}' --argjson t "$grant_now" \
            --slurpfile g "$grant_dir/grants/$p-${grant_starts[i]}-$sid.json"
        done
      done
      exit 0
    fi
    named=(${left[@]+"${left[@]}"} ${unread[@]+"${unread[@]}"})
  elif [ "${#tree_named[@]}" -gt 0 ]; then
    tree_fail=1
  elif [ "$web" = 1 ]; then
    exit 0 # only targets that are no numbers: they pass in a web session
  fi
fi

if [ "${#denies[@]}" -gt 0 ]; then
  broad=1; detail="$(join "${denies[@]}")"
elif [ "${#asks[@]}" -gt 0 ] || [ "${#named[@]}" -gt 0 ]; then
  broad=0
  all=()
  if [ "${#named[@]}" -gt 0 ]; then all+=("${named[@]}"); fi
  if [ "${#asks[@]}" -gt 0 ]; then all+=("${asks[@]}"); fi
  detail="$(join "${all[@]}")"
else
  exit 0
fi

rule="Core rule K5: end a foreign process or a foreign AI session only after an explicit yes to exactly that action from the session's owner or the maintainer; for a process, the orchestrator's journaled grant counts as that yes."
# The hook never asks (ww3d/playbook#511): a permission prompt waits for a click nobody gives, in a background
# session (`claude --bg`, ww3d/playbook#356) and in a foreground one whose maintainer is away alike. What is not
# the session's own is denied; the question goes to the session's owner and on to the orchestrator, whose grant
# lets the same command pass while that process runs (ww3d/playbook#516, #531).
owner="Do not retry it here in another form. Send the question to the owner of this session (its controller or the orchestrator; without one, the maintainer) through the session-delivery tool; it goes on to the orchestrator, which checks the process and grants its ending with grant-kill.sh. Once granted, run the same command once more. A background task this session started itself is stopped with the harness's task stop (TaskStop), not with a kill command."
if [ "$web" = 1 ] && [ "${tree_fail:-0}" = 0 ]; then
  reason="Blocked: ${detail} is this session's own Claude Code process or one of its ancestors; ending it ends the session. Every other process of a web session may be ended."
elif [ "$web" = 1 ]; then
  reason="Blocked: this session's process tree could not be read, so no number can be told apart from its own Claude Code process (${detail}). No grant reaches a web session; end the process by name or filter (pkill, killall, Stop-Process -Name), which passes here."
elif [ "$broad" = 1 ]; then
  reason="${rule} Blocked, broad ending: ${detail}. End a single process by its number (kill <pid>, Stop-Process -Id <pid>, taskkill /PID <pid>): one this session started passes, a foreign one only with the orchestrator's grant, a name, pattern or filter never. ${owner}"
else
  if [ "${tree_fail:-0}" = 0 ]; then why="not a process this session started"
  else why="this session's process tree could not be read, so no process counts as its own"; fi
  reason="${rule} Blocked: ${why} (${detail}). ${owner}"
  if [ "${#grant_why[@]}" -gt 0 ]; then reason+=" No grant passes: $(join "${grant_why[@]}")."; fi
  cmds=()
  session_id
  for ((i = 0; i < ${#grant_pids[@]}; i++)); do
    ! is_granted "${grant_pids[i]}" || continue
    [ -z "${grant_starts[i]}" ] || cmds+=("bash .claude/hooks/lib/grant-kill.sh --pid ${grant_pids[i]} --start ${grant_starts[i]} --session ${sid:-<session-id>} --repo '${CLAUDE_PROJECT_DIR:-$PWD}' --clones <clones-folder> --reason '<why>'")
  done
  if [ "${#cmds[@]}" -gt 0 ]; then
    reason+=" The orchestrator's command, per process, from a clone with the playbook hooks: $(join "${cmds[@]}")"
  fi
fi
deny_with "$reason"
