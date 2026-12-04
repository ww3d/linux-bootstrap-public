# shellcheck shell=bash
#
# Where each here-document body goes (ww3d/playbook#734): it is data only where it reaches harmless commands or a git or
# gh that keeps it, and nothing else of the call can run it (hf_all_quiet). Sourced by lib/heredoc-kill.sh; bash
# builtins only; pb-hook's side is src/shell/heredoc/kill/flow.rs.
#
#   hf_data_bodies <command lines in lower case> <number of bodies>   sets hf_data, one 0/1 per body; 1 where the
#                                                                    lines are not followed
# shellcheck source=SCRIPTDIR/heredoc-grammar.sh
. "${BASH_SOURCE[0]%/*}/heredoc-grammar.sh" || return 1
# shellcheck source=SCRIPTDIR/heredoc-programs.sh
. "${BASH_SOURCE[0]%/*}/heredoc-programs.sh" || return 1

hf_members() { # compound -> hf_list_of: the commands inside it
  local i at
  hf_list_of=""
  for i in "${!c_pipe[@]}"; do
    at=${c_within[i]}
    while [ "$at" -ge 0 ]; do
      if [ "$at" = "$1" ]; then hf_list_of+=" $i"; break; fi
      at=${c_within[at]}
    done
  done
}
hf_reaches() { # command: adds it with everything its output reaches; 1 where it becomes the name of a command
  local at="$1" i m
  [[ $reached != *" $at "* ]] || return 0
  reached+="$at "
  for i in "${!c_pipe[@]}"; do
    [ "$i" -gt "$at" ] && [ "${c_pipe[i]}" = "${c_pipe[at]}" ] && [ "${c_by[i]}:${c_place[i]}" = "${c_by[at]}:${c_place[at]}" ] || continue
    hf_reaches "$i" || return 1
    if [ "${c_comp[i]}" = 1 ]; then
      hf_members "$i"
      for m in $hf_list_of; do hf_reaches "$m" || return 1; done
    fi
  done
  # `> >(sh)`: the commands inside an output substitution read what is written.
  # So do those of any substitution: they inherit the input.
  for i in "${!c_pipe[@]}"; do
    [ "${c_by[i]}" != "$at" ] || hf_reaches "$i" || return 1
  done
  if [ "${c_within[at]}" -ge 0 ]; then hf_reaches "${c_within[at]}" || return 1; fi
  if [ "${c_by[at]}" -ge 0 ]; then
    case "${c_place[at]}" in
      n) return 1 ;;
      v) kept=1 ;;
    esac
    hf_reaches "${c_by[at]}" || return 1
  fi
}
hf_writes() { # 0 where one of the reached commands writes what it gets to a file
  local i w
  for i in $reached; do
    hf_created "$i"
    for w in $hf_list_of; do [[ ${w_text[w]} == -* || ${w_text[w]} == /dev/null ]] || return 0; done
  done
  return 1
}
hf_body() { # body number -> 0 where it is data; 1 where it is a command
  local reader="" i m reached=" " kept=0
  for i in "${!c_pipe[@]}"; do
    if [[ " ${c_bodies[i]} " == *" $1 "* ]]; then reader=$i; break; fi
  done
  [ -n "$reader" ] || return 1
  if [ "${c_comp[reader]}" = 1 ]; then
    hf_members "$reader"
    for m in $hf_list_of; do hf_reaches "$m" || return 1; done
  fi
  hf_reaches "$reader" && [ "$kept" = 0 ] || return 1
  # git and gh may take commands from what is written beside them.
  for i in $reached; do
    ! hf_stores "$i" || ! hf_writes || return 1
  done
  hf_all_quiet
}
# shellcheck disable=SC2034 # lib/heredoc-kill.sh reads hf_data
hf_data_bodies() { # lines count -> global hf_data
  local lines="$1" count="$2" i
  hf_data=()
  for ((i = 0; i < count; i++)); do hf_data[i]=0; done
  # Inside `((..))`, `$[..]` and `${..}` a `<<` is no here-document, which this reader does not tell apart.
  local shift_re='\$\{[^}]*<<'
  [[ $lines != *'(('* && $lines != *'$['* ]] && ! [[ $lines =~ $shift_re ]] || return 1
  hg_read "$lines" || return 1
  [ "$hg_bodies" = "$count" ] || return 1
  # `exec >file` moves the output of every later command, behind `command` or `builtin` too.
  local w
  for i in "${!c_pipe[@]}"; do
    [ -n "${c_in[i]}${c_out[i]}" ] || continue
    for w in ${c_args[i]}; do [ "${w_text[w]}" != exec ] || return 0; done
  done
  for ((i = 0; i < count; i++)); do
    ! hf_body "$i" || hf_data[i]=1
  done
}
