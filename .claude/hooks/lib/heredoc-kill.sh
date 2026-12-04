# shellcheck shell=bash
# shellcheck disable=SC2034 # hd_out is the result the sourcing hook reads
#
# The heredoc reading of guard-kill.sh (ww3d/playbook#734), strict where lib/heredoc.sh is not: a body is data only
# where lib/heredoc-flow.sh can tell where it goes and every command of the call is harmless. Where the lines are not
# followed, or lib/heredoc-flow.sh cannot be loaded, every body stays code. Bash builtins only.
#
#   strip_kill_heredocs <text>   sets hd_out: the text with each heredoc body that only data takes blanked
# shellcheck source=SCRIPTDIR/heredoc.sh
. "${BASH_SOURCE[0]%/*}/heredoc.sh" || return 1
# shellcheck source=SCRIPTDIR/heredoc-flow.sh
. "${BASH_SOURCE[0]%/*}/heredoc-flow.sh" 2>/dev/null || hf_data_bodies() { return 1; }

# Quotes over more than one line, which the line-wise reading of the operators does not know. hd_stack holds the open
# quotes (', ", A for $'..') and brackets, the innermost last.
quote_line() { # command line -> global hd_hidden: 1 where a << of it lies in a quote that an earlier line opened
  local s="$1" pre c top prev=" " old=${#hd_stack}
  hd_hidden=0
  while [ -n "$s" ]; do
    pre="${s%%[\\\'\"\(\)#<\$]*}"
    if [ -n "$pre" ]; then prev="${pre: -1}"; s="${s:${#pre}}"; continue; fi
    c="${s:0:1}"; s="${s:1}"; top=""
    [ -z "$hd_stack" ] || top="${hd_stack: -1}"
    if [ "$c${s:0:1}" = '<<' ] && [[ $top == [\'\"A] ]] && [ "${#hd_stack}" -le "$old" ]; then hd_hidden=1; fi
    case "$top" in
      \') [ "$c" != \' ] || hd_stack="${hd_stack%?}" ;;
      A) case "$c" in \') hd_stack="${hd_stack%?}" ;; \\) s="${s:1}" ;; esac ;;
      \") case "$c" in
           \") hd_stack="${hd_stack%?}" ;;
           \\) s="${s:1}" ;;
           \$) if [ "${s:0:1}" = '(' ]; then hd_stack+='('; s="${s:1}"; fi ;;
         esac ;;
      *) case "$c" in
           \\) s="${s:1}" ;;
           \') if [ "$prev" = '$' ]; then hd_stack+=A; else hd_stack+=\'; fi ;;
           \" | \() hd_stack+="$c" ;;
           \)) [ "$top" != '(' ] || hd_stack="${hd_stack%?}" ;;
           \#) [[ $prev != [[:space:]\;\|\&\(\)] ]] || break ;;
         esac ;;
    esac
    [ "${#hd_stack}" -ge "$old" ] || old=${#hd_stack}
    prev="$c"
  done
}
strip_kill_heredocs() { # text -> global hd_out
  hd_out="$1"
  [[ $1 == *'<<'* ]] || return 0
  local -a lines dash quoted delim ahead=() bodies=() closing=() plain=()
  local hd_strict=1 line out="" outside="" rest after body cmp j k=0 n found i hd_stack="" hd_hidden
  local op_re='(^|[^<])<{2}(-?)[[:space:]]*(\\?)(["'"'"']?)([^][:space:];|&<>()"'"'"'\\]+)(["'"'"']?)'
  mapfile -t lines <<<"$1"
  n=${#lines[@]}
  while [ "$k" -lt "$n" ]; do
    line="${lines[k]}"; k=$((k + 1))
    out+="${line}"$'\n'; outside+="${line}"$'\n'
    # A trailing backslash continues the command: the bodies start only after its last line.
    while [[ ${line%$'\r'} == *\\ ]] && [ "$k" -lt "$n" ]; do
      line="${line%$'\r'}"; line="${line%\\} ${lines[k]}"
      out+="${lines[k]}"$'\n'; outside+="${lines[k]}"$'\n'; k=$((k + 1))
    done
    ops_text "$line"; rest="$ops_out"; dash=(); quoted=(); delim=()
    while [[ $rest =~ $op_re ]]; do
      after="${rest#*"${BASH_REMATCH[0]}"}"
      # Text glued to the word belongs to the closing word, which is then not read here.
      if [ -z "$after" ] || [[ $after == [[:space:]\;\|\&\<\>\(\)\`]* ]]; then
        dash+=("${BASH_REMATCH[2]}"); delim+=("${BASH_REMATCH[5]}")
        if [ -n "${BASH_REMATCH[3]}${BASH_REMATCH[4]}${BASH_REMATCH[6]}" ]; then quoted+=(1); else quoted+=(0); fi
      fi
      rest="$after"
    done
    quote_line "$line"
    [ "${#delim[@]}" -gt 0 ] || continue
    # An operator read inside a string of several lines opens nothing: the whole text stays.
    [ "$hd_hidden" = 0 ] || return 0
    for ((j = 0; j < ${#delim[@]}; j++)); do
      body=""; found=0
      while [ "$k" -lt "$n" ]; do
        line="${lines[k]}"; k=$((k + 1))
        cmp="${line%$'\r'}"
        if [ -n "${dash[j]}" ]; then cmp="${cmp#"${cmp%%[!$'\t']*}"}"; fi
        if [ "$cmp" = "${delim[j]}" ]; then found=1; break; fi
        body+="${line}"$'\n'
      done
      [ "$found" = 1 ] || return 0
      ahead+=("$out"); out=""
      bodies+=("$body"); closing+=("$line"); plain+=("${quoted[j]}")
    done
  done
  # Each body is judged by where it goes; where the lines are not followed, every body stays code.
  local -a hf_data=()
  hf_data_bodies "${outside,,}" "${#bodies[@]}" || return 0
  if [ "${#bodies[@]}" -gt 0 ] && [[ " ${hf_data[*]} " != *' 1 '* ]]; then return 0; fi
  rest=""
  for i in "${!bodies[@]}"; do
    rest+="${ahead[i]}"
    if [ "${hf_data[i]}" != 1 ]; then rest+="${bodies[i]}${closing[i]}"$'\n'
    elif [ "${plain[i]}" = 1 ]; then rest+=$'\n'
    else subst_only "${bodies[i]}"; rest+="${sub_out}"$'\n'; fi
  done
  out="$rest$out"
  hd_out="${out%$'\n'}"
}
