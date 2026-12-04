# shellcheck shell=bash
# shellcheck disable=SC2016 # `$(` is text here
# shellcheck disable=SC2034 # the arrays are what lib/heredoc-flow.sh reads
#
# The command lines around the here-document bodies, read as the shell's grammar nests them: words, simple commands,
# pipelines, compounds and substitutions (ww3d/playbook#734). Bash builtins only; pb-hook's side is
# src/shell/heredoc/kill/grammar/.
#
#   hg_read <text in lower case>   0 and the arrays below; 1 where the text is not one this reader follows
#
# Per command: c_pipe, c_within (compound it stands in), c_by and c_place (command whose word holds its
# substitution, and n=name, v=value, a=argument), c_comp, c_head (first word), c_args, c_in, c_out (word numbers),
# c_bodies (here-documents it reads). Per word: w_text (quotes removed), w_open (only known when the command runs).
# hg_bodies counts the here-document operators.

hg_command() { # -> the current command of the list, started where there is none
  [ "$current" -lt 0 ] || return 0
  piped=0
  current=${#c_pipe[@]}
  c_pipe[current]=$pipe; c_within[current]=$within; c_by[current]=$by; c_place[current]=$place; c_comp[current]=0
  c_head[current]=""; c_args[current]=""; c_in[current]=""; c_out[current]=""; c_bodies[current]=""
}
hg_add() { # command args|in|out text open -> the word is stored
  local w=${#w_text[@]}
  w_text[w]="$3"; w_open[w]="$4"
  case "$2" in
    args) [ -n "${c_args[$1]}" ] || c_head[$1]="$3"; c_args[$1]+=" $w" ;;
    in) c_in[$1]+=" $w" ;;
    out) c_out[$1]+=" $w" ;;
  esac
}
hg_blanks() {
  while :; do
    case "$hg_s" in
      [$' \t\r']*) hg_s="${hg_s:1}" ;;
      \\$'\n'*) hg_s="${hg_s:2}" ;;
      \\$'\r\n'*) hg_s="${hg_s:3}" ;;
      *) return 0 ;;
    esac
  done
}
hg_open() { # opener: the current command becomes a compound that holds what follows
  hg_command
  c_comp[current]=1; hg_add "$current" args "$1" 0
  opened+=("$current"); within=$current; current=-1; pipe=$((++hg_pipes))
}
hg_close() { # the closed compound takes what follows: redirections and pipes
  local at=${opened[-1]}
  unset 'opened[-1]'
  within=${c_within[at]}; current=$at; pipe=${c_pipe[at]}
}
hg_word() { # command place -> hg_text, hg_isopen, hg_plain; substitutions are read as lists of their own
  local cmd="$1" where="$2" text="" isopen=0 plain=1 quoted=0 pre c next assigns
  while [ -n "$hg_s" ]; do
    if [ "$quoted" = 1 ]; then pre="${hg_s%%[\"\\\$\`]*}"
    else pre="${hg_s%%[$' \t\r\n;&|()<>"\'\\$`*?[{']*}"; fi
    text+="$pre"; hg_s="${hg_s:${#pre}}"
    [ -n "$hg_s" ] || break
    c="${hg_s:0:1}"; next="${hg_s:1:1}"
    if [ "$quoted" = 0 ]; then
      case "$c" in
        ' '|$'\t'|$'\r'|$'\n'|';'|'&'|'|'|')') break ;;
        '<'|'>') [ "$next" = '(' ] || break ;;
      esac
    fi
    hg_s="${hg_s:1}"
    case "$c" in
      '"') quoted=$((1 - quoted)); plain=0 ;;
      "'")
        pre="${hg_s%%\'*}"; [ "$pre" != "$hg_s" ] || return 1
        text+="$pre"; hg_s="${hg_s:${#pre}+1}"; plain=0 ;;
      \\)
        plain=0
        case "$hg_s" in
          $'\r\n'*) hg_s="${hg_s:2}" ;;
          $'\n'*) hg_s="${hg_s:1}" ;;
          *) text+="${hg_s:0:1}"; hg_s="${hg_s:1}" ;;
        esac ;;
      '`')
        isopen=1; plain=0; text+='$'
        hg_list '`' "$cmd" "$where" -1 || return 1 ;;
      '$'|'<'|'>')
        # `$'...'` has escapes of its own: read as plain quotes, `\'` would hide the commands after it.
        if [ "$c" = '$' ] && [ "$quoted" = 0 ] && [ "$next" = "'" ]; then
          hg_s="${hg_s:1}"; plain=0
          while :; do
            pre="${hg_s%%[\'\\]*}"; [ "$pre" != "$hg_s" ] || return 1
            text+="$pre"; c="${hg_s:${#pre}:1}"; hg_s="${hg_s:${#pre}+1}"
            [ "$c" = \\ ] || break
            # What an escape stands for is only known when the command runs.
            if [ "$isopen" = 0 ]; then isopen=1; text+='$'; fi
            text+="${hg_s:0:1}"; hg_s="${hg_s:1}"
          done
        elif [ "$next" = '(' ]; then
          hg_s="${hg_s:1}"; isopen=1; plain=0
          # `${x:=$(..)}` assigns the output.
          assigns="$where"
          if [[ $text == *'${'* && $text == *= ]]; then assigns=v; fi
          text+='$'
          hg_list ')' "$cmd" "$assigns" -1 || return 1
        else isopen=1; text+="$c"; fi ;;
      '(') [ "$quoted" = 1 ] || return 1; text+="$c" ;;
      '*'|'?'|'['|'{')
        # Braces expand to other names like a glob does.
        if [ "$c" != '[' ] || [ -n "$text" ]; then isopen=1; fi
        text+="$c" ;;
      *) text+="$c" ;;
    esac
  done
  [ "$quoted" = 0 ] || return 1
  hg_text="$text"; hg_isopen=$isopen; hg_plain=$plain
}
hg_target() { # command -> the word behind a redirection operator
  hg_blanks
  hg_word "$1" a
}
hg_redirection() {
  local cmd kind=out
  hg_command; cmd=$current
  case "$hg_s" in
    '<<<'*) hg_s="${hg_s:3}"; kind=in ;;
    '<<'*)
      hg_s="${hg_s:2}"; hg_s="${hg_s#-}"
      hg_target "$cmd" || return 1
      c_bodies[cmd]+=" $hg_bodies"; hg_bodies=$((hg_bodies + 1))
      return 0 ;;
    '>&'*|'<&'*)
      hg_s="${hg_s:2}"
      hg_target "$cmd" || return 1
      [[ $hg_text == *[!0-9-]* ]] || return 0
      hg_add "$cmd" out "$hg_text" "$hg_isopen"
      return 0 ;;
    '<>'*) hg_s="${hg_s:2}" ;;
    '&>>'*) hg_s="${hg_s:3}" ;;
    '&>'*|'>>'*|'>|'*) hg_s="${hg_s:2}" ;;
    '>'*) hg_s="${hg_s:1}" ;;
    *) hg_s="${hg_s:1}"; kind=in ;;
  esac
  hg_target "$cmd" || return 1
  hg_add "$cmd" "$kind" "$hg_text" "$hg_isopen"
}
hg_word_of() { # one word at a command or argument position
  local started=$current cmd w spot=a rest names=1
  hg_command; cmd=$current
  for w in ${c_args[cmd]}; do [[ ${w_text[w]} =~ ^[a-z_][a-z0-9_]*= ]] || names=0; done
  if [ "$names" = 1 ]; then
    rest="${hg_s%%[$' \t\r\n;&|()<>']*}"
    if [[ $rest =~ ^[a-z_][a-z0-9_]*= || $rest == *'=$' ]]; then spot=v; else spot=n; fi
  fi
  hg_word "$cmd" "$spot" || return 1
  # A descriptor number belongs to the redirection behind it.
  if [ "$hg_plain" = 1 ] && [[ -n $hg_text && $hg_text != *[!0-9]* && $hg_s == [\<\>]* ]]; then return 0; fi
  if [ "$started" -lt 0 ] && [ "$hg_plain" = 1 ]; then
    case "$hg_text" in
      case|function|alias|select|coproc) return 1 ;;
      for)
        # The words up to the list belong to the loop itself.
        local bodies_before=$hg_bodies
        while :; do
          hg_blanks
          case "$hg_s" in ''|';'*|$'\n'*) break ;; esac
          hg_target "$cmd" || return 1
          hg_add "$cmd" in "$hg_text" "$hg_isopen"
        done
        # A body in the loop's words reaches the loop variable, which is not followed.
        [ "$hg_bodies" = "$bodies_before" ] || return 1
        hg_open for; return 0 ;;
      '{'|if|while|until) hg_open "$hg_text"; return 0 ;;
      '}'|fi|done)
        current=-1
        [ "${#opened[@]}" -gt 0 ] || return 1
        unset 'c_pipe[cmd]'
        hg_close; return 0 ;;
      then|else|elif|do|'!') unset 'c_pipe[cmd]'; current=-1; return 0 ;;
    esac
  fi
  hg_add "$cmd" args "$hg_text" "$hg_isopen"
}
hg_list() { # end ('' text, ')', '`') by place within -> one list of commands
  local end="$1" by="$2" place="$3" within="$4" current=-1 pipe piped=0
  local -a opened=()
  pipe=$((++hg_pipes))
  while :; do
    hg_blanks
    case "$hg_s" in
      '') [ -z "$end" ] && [ "${#opened[@]}" = 0 ]; return ;;
      '#'*) hg_s="${hg_s#"${hg_s%%$'\n'*}"}" ;;
      '`'*)
        if [ "$end" = '`' ]; then hg_s="${hg_s:1}"; [ "${#opened[@]}" = 0 ]; return; fi
        hg_word_of || return 1 ;;
      ')'*)
        hg_s="${hg_s:1}"
        if [ "${#opened[@]}" -gt 0 ] && [ "${c_head[opened[-1]]}" = '(' ]; then hg_close
        else [ "$end" = ')' ] && [ "${#opened[@]}" = 0 ]; return; fi ;;
      '('*)
        # `name()` defines a function: any name may mean anything after it.
        [ "$current" -lt 0 ] || return 1
        hg_s="${hg_s:1}"; hg_open '(' ;;
      $'\n'*)
        hg_s="${hg_s:1}"
        # A line that ends in a pipe goes on.
        [ "$piped" = 1 ] && [ "$current" -lt 0 ] || { current=-1; pipe=$((++hg_pipes)); } ;;
      ';'*) hg_s="${hg_s:1}"; current=-1; pipe=$((++hg_pipes)) ;;
      '&>'*) hg_redirection || return 1 ;;
      '&'*) hg_s="${hg_s:1}"; hg_s="${hg_s#&}"; current=-1; pipe=$((++hg_pipes)) ;;
      '||'*) hg_s="${hg_s:2}"; current=-1; pipe=$((++hg_pipes)) ;;
      '|'*) hg_s="${hg_s:1}"; hg_s="${hg_s#&}"; current=-1; piped=1 ;;
      '<'\(*|'>'\(*) hg_word_of || return 1 ;;
      '<'*|'>'*) hg_redirection || return 1 ;;
      *) hg_word_of || return 1 ;;
    esac
  done
}
hg_read() { # text
  hg_s="$1"; hg_pipes=0; hg_bodies=0
  c_pipe=(); c_within=(); c_by=(); c_place=(); c_comp=(); c_head=(); c_args=(); c_in=(); c_out=(); c_bodies=()
  w_text=(); w_open=()
  hg_list '' -1 a -1
}
