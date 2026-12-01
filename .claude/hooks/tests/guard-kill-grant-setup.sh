# shellcheck shell=bash
# Shared setup of the guard-kill-grant sections under cases/, sourced after harness.sh where /proc is there: the
# stand-in clones, the probe helper, the two probes both need, the callers of the hook and of grant-kill, and the
# end of the probes.
# shellcheck disable=SC2016 # the probe scripts hold shell syntax as text, never to expand here
# shellcheck disable=SC2154 # fix, hooks and guard come from harness.sh
# shellcheck disable=SC2034 # the variables below are read by the section files that source this one

# Real probe processes under a stand-in clone folder; each ends with the section. The folder and the clock are injected
# (GUARD_KILL_DIR, GUARD_KILL_NOW), so no case waits on the real clock; a sibling probe stands in for the asking
# session's process, which makes the probes foreign to it.
grant="$hooks/lib/grant-kill.sh"
  gd="$fix/grant" gnow=2000000000
  gclones="$fix/clones"; grepo="$gclones/asker/repo"
  mkdir -p "$grepo" "$gclones/c1/bin" "$gclones/c2" "$gclones/c3" "$fix/keep"
  win_of() { local w; if read -r w 2>/dev/null <"/proc/$1/winpid"; then printf '%s' "$w"; else printf '%s' "$1"; fi; }
  # Each probe is a bash that prints its own number once it runs - a signal, not a wait. Read from outside, the
  # Windows number of a fresh MSYS child is still the one of the fork, which ends when the program starts.
  g_bin="$(command -v bash)"; g_ext=""
  if [ -e "$g_bin.exe" ]; then g_bin="$g_bin.exe"; g_ext=.exe; fi
  cp "$g_bin" "$gclones/c1/bin/bash$g_ext"; cp "$g_bin" "$gclones/c1/bin/claude$g_ext"
  # A probe lives while the section runs and ends on a signal, never on a clock: it reads a fifo whose write end
  # only the section holds, and the read ends once the section is gone. The write end is opened write-only
  # (a read-write handle shows no end of file to the reader under MSYS), after a read-write handle let it open.
  mkfifo "$fix/hold"; exec {g_hold_rw}<>"$fix/hold"; exec {g_hold_fd}>"$fix/hold"; exec {g_hold_rw}<&-
  g_hold="read -r _ <'$fix/hold'; :" # single quotes: the path survives the double-quoted -c of the c3 probe
  g_say='read -r w 2>/dev/null </proc/$$/winpid || w=$$; echo "$w"; '"$g_hold"
  printf '%s\n' "$g_say" >"$gclones/c2/run.sh"
  printf '%s\n' 'read -r _ < <("$1" -c "echo up; '"$g_hold"'")' "$g_say" >"$gclones/c3/run.sh"
  probe() { # global name, program, args...: starts the probe and sets the name to its number
    local fd n="$1"; shift
    exec {fd}< <("$@" {g_hold_fd}>&-) # the probe must not hold the fifo itself, or it would never see it close
    read -r "${n?}" <&"$fd"
    g_fds+=("$fd")
  }
  g_fds=() g_copy="" g_tool="" g_agent="" g_root="" g_interp="" g_above=""
  probe g_copy "$gclones/c1/bin/bash$g_ext" -c "$g_say"
  probe g_root "$g_bin" -c "$g_say"
  gk() { # session, command -> global gk_out: the hook's answer for a PowerShell call
    local gk_c gk_s; js "$2"; gk_c="$REPLY"; js "$1"; gk_s="$REPLY"
    gk_out="$(printf '{"session_id":%s,"hook_event_name":"PreToolUse","tool_name":"PowerShell","tool_input":{"command":%s}}\n' "$gk_s" "$gk_c" |
      CLAUDE_PROJECT_DIR="$grepo" GUARD_KILL_ROOT_PID="$g_root" GUARD_KILL_DIR="$gd" GUARD_KILL_NOW="${gk_now:-$gnow}" \
      bash "$guard" 2>&1)"
  }
  gkv() { # label, expected (allow|deny), session, command, [reason fragment]
    local got=allow
    gk "$3" "$4"
    [ -z "$gk_out" ] || got="$(jq -r '.hookSpecificOutput.permissionDecision // "ERR"' <<<"$gk_out" 2>/dev/null)"
    expect "$1" "$2" "$got"
    if [ -n "${5:-}" ]; then check_contains "$1: reason" "$5" "$gk_out"; fi
  }
  gr() { # label, expected exit, output fragment, grant-kill args... -> global gr_out
    local rc
    gr_out="$(CLAUDE_CODE_SESSION_ID="${gr_me-orch}" GUARD_KILL_DIR="$gd" GUARD_KILL_NOW="${gr_now:-$gnow}" \
      bash "$grant" "${@:4}" 2>&1)"; rc=$?
    expect "$1" "$2" "$rc"
    if [ -n "$3" ]; then check_contains "$1: says" "$3" "$gr_out"; fi
  }
  start_of() { # pid -> the start the denial's ready command names (empty when none)
    local re="--pid $1 --start ([0-9]+) "
    gk req0 "Stop-Process -Id $1"
    if [[ $gk_out =~ $re ]]; then printf '%s' "${BASH_REMATCH[1]}"; fi
  }
  clone_args() { printf '%s\n' --repo "$grepo" --clones "$gclones" --reason probe; }
  journal_has() { # label, jq condition on a journal line
    if [ -n "$(jq -c "select($2)" "$gd/journal.jsonl" 2>/dev/null)" ]; then
      ok "$1" logged; else bad "$1" missing logged; fi
  }
  mapfile -t gca < <(clone_args)
  s_copy="$(start_of "$g_copy")"

  # Ends every probe the section started -> global g_left, 0 when none is left.
  g_end_probes() {
  # The native probe holds its working folder open, which would keep the run's folder from going: it is ended
  # here, as the test's own child, and its pipe closes once it is gone.
  for x in ${g_cwd_fds[@]+"${g_cwd_fds[@]}"}; do taskkill //PID "${x%%:*}" //F >/dev/null 2>&1 || true; cat <&"${x#*:}" >/dev/null; done
  # The section lets go of the write end of the fifo; every probe then ends, and the pipe of each closes with it.
  # Reading the pipes to their end is waiting on that signal; the limit only guards against a hang.
  exec {g_hold_fd}>&-
  timeout 120 bash -c 'for fd; do cat <&"$fd" >/dev/null; done' _ "${g_fds[@]}"; g_left=$?
  for fd in "${g_fds[@]}"; do exec {fd}<&-; done
  }
