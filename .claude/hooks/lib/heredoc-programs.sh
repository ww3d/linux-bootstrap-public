# shellcheck shell=bash
#
# What a command of a call beside a here-document is, and whether nothing of the call can run its body
# (ww3d/playbook#734). Sourced by lib/heredoc-flow.sh; bash builtins only; pb-hook's side is
# src/shell/heredoc/kill/programs.rs and quiet.rs.
# shellcheck disable=SC2154 # the arrays are lib/heredoc-grammar.sh's

hf_name_at() { # command -> hf_at (word number of the command word, "" where there is none), hf_program
  local w
  hf_at=""; hf_program=""
  for w in ${c_args[$1]}; do
    [[ ${w_text[w]} =~ ^[a-z_][a-z0-9_]*= ]] && continue
    hf_at=$w; hf_program="${w_text[w]##*/}"
    return 0
  done
}
# An assignment can make git, gh or a name run what a file says.
hf_assigns() { # command
  local first
  read -r first _ <<<"${c_args[$1]}"
  [ -n "$first" ] && [[ ${w_text[first]} =~ ^[a-z_][a-z0-9_]*= ]]
}
# A program that runs nothing it finds in a file, without an assignment; a bare redirection runs nothing either.
hf_is_harmless() { # command
  ! hf_assigns "$1" || return 1
  hf_name_at "$1"
  [ -n "$hf_at" ] || return 0
  [ "${w_open[hf_at]}" = 0 ] || return 1
  local w
  case "$hf_program" in
    # `printf -v` assigns, `sort --compress-program` runs what it names.
    printf) for w in ${c_args[$1]}; do [[ ${w_text[w]} != -v* ]] || return 1; done ;;
    sort) for w in ${c_args[$1]}; do [[ ${w_text[w]} != --co* ]] || return 1; done ;;
    test|'[') ! hf_subscript "$1" || return 1 ;;
    basename|cat|cmp|cp|cut|date|diff|dirname|du|echo|egrep|false|fgrep|grep|head|jq|ls|md5sum|mkdir|mv|nl|pwd|realpath|rm|rmdir|sha256sum|sleep|stat|tail|tee|touch|tr|true|uniq|wc) ;;
    *) return 1 ;;
  esac
}
# `test -v` takes an array element, whose index runs the substitutions written in it.
hf_subscript() { # command
  local w option=0 element=0
  for w in ${c_args[$1]}; do
    [ "${w_text[w]}" != -v ] || option=1
    [[ ${w_text[w]} != *\[*@(\$\(|\`)* ]] || element=1
  done
  [ "$option$element" = 11 ]
}
hf_stores() { # command: git and gh keep what they read
  hf_name_at "$1"
  [[ $hf_program == @(git|gh) ]]
}
# git and gh calls that keep or send what they get, with no assignment and no option in front of the subcommand, where
# git takes another configuration or folder.
hf_safe_store() { # command
  ! hf_assigns "$1" || return 1
  local name first second
  read -r name first second _ <<<"${c_args[$1]}"
  [ -n "$first" ] || return 1
  case "${w_text[name]##*/} ${w_text[first]}" in
    'git add'|'git commit'|'git push'|'git status') return 0 ;;
    'gh pr'|'gh issue') [ -n "$second" ] && [[ ${w_text[second]} == @(create|comment|edit|review) ]]; return ;;
  esac
  return 1
}
# A name behind a path of its own can be a written file that only bears a harmless name.
hf_found_by_name() { # command
  hf_name_at "$1"
  [ -n "$hf_at" ] || return 0
  local word="${w_text[hf_at]}"
  [[ $word != */* || $word == /usr/bin/* || $word == /bin/* ]]
}
# The words a command may create a file from: its outputs, and the arguments of what writes the files it names.
hf_created() { # command -> hf_list_of
  local w seen=0
  hf_list_of="${c_out[$1]}"
  hf_name_at "$1"
  [[ $hf_program == @(tee|cp|mv|sort|uniq) ]] || return 0
  for w in ${c_args[$1]}; do
    [ "$seen" = 0 ] || hf_list_of+=" $w"
    [ "$w" != "$hf_at" ] || seen=1
  done
}
# Whether a created file may stand where the shell finds a command of the call by its name. A pattern or variable can
# be any name, which counts beside `rm`.
hf_may_shadow() {
  local i w name programs=" " removes=0 hf_list_of
  for i in "${!c_pipe[@]}"; do
    [ "${c_comp[i]}" = 0 ] || continue
    hf_name_at "$i"
    [ -z "$hf_program" ] || programs+="$hf_program "
    [ "$hf_program" != rm ] || removes=1
  done
  for i in "${!c_pipe[@]}"; do
    hf_created "$i"
    for w in $hf_list_of; do
      name="${w_text[w]##*/}"
      [ "$removes${w_open[w]}" != 11 ] || [[ $name != *[\$\*\?\[\{]* ]] || return 0
      [ -z "$name" ] || [[ $programs != *" $name "* ]] || return 0
    done
  done
  return 1
}
# Whether each command of the call is harmless, or a git or gh that keeps the body (hf_body's `reached`), each is found
# by its name, and no created file bears the name of one of them. A program may reach a written file without naming
# it, and git or gh take commands from configuration, hooks and aliases: every command counts, in whatever order.
hf_all_quiet() {
  local i
  for i in "${!c_pipe[@]}"; do
    [ "${c_comp[i]}" = 0 ] || continue
    hf_is_harmless "$i" || { [[ $reached == *" $i "* ]] && hf_safe_store "$i"; } || return 1
    hf_found_by_name "$i" || return 1
  done
  ! hf_may_shadow
}
