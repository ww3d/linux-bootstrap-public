#!/usr/bin/env bash
# `pb-hook own-tree` gives what lib/own-tree.ps1 gives (ww3d/playbook#734): run it through `parity.sh own-tree`.
# Windows only, the platform the ps1 file runs on. The probes are processes this script starts itself; they end
# when it closes their input. PB_HOOK_BIN names another program than the checked-in one.
# shellcheck source=SCRIPTDIR/harness.sh
. "$(dirname "${BASH_SOURCE[0]}")/harness.sh"

case "${OSTYPE:-}" in
  msys* | cygwin*) ;;
  *) echo "== own-tree parity: lib/own-tree.ps1 runs on Windows only =="; finish; exit ;;
esac
program="${PB_HOOK_BIN:-$hooks/bin/win-x64/pb-hook.exe}"
script="$(cygpath -w "$hooks/lib/own-tree.ps1")"

# A shell with a child of its own: a probe with a descendant to describe.
coproc probe { cat | cat; }
probe_in="${probe[1]}"
IFS= read -r self < "/proc/$$/winpid"
# shellcheck disable=SC2154 # coproc sets it
IFS= read -r child < "/proc/$probe_PID/winpid"
IFS= read -r above < "/proc/$PPID/winpid" 2>/dev/null || above="$self"
gone=999999

same() { # name, arguments... -> both sides give the same lines and exit code
  local name="$1" a b ra rb; shift
  a="$(pwsh -NoProfile -NonInteractive -File "$script" "$@" 2>/dev/null)"; ra=$?
  b="$("$program" own-tree "$@" 2>/dev/null)"; rb=$?
  expect "$name: output and exit code" "$ra ${a//$'\r'/}" "$rb ${b//$'\r'/}"
}

echo "== own-tree parity: the same output and exit code =="
same 'targets under the root' -Self "$self" -Root "$self" -Target "$child $self $above $gone 4 0"
same 'targets with web'       -Self "$self" -Root "$self" -Web -Target "$child $self $above"
same 'targets under a parent' -Self "$self" -Root "$above" -Target "$child, $self"
same 'a root that is gone'    -Self "$self" -Root "$gone" -Target "$child"
same 'no session process'     -Self "$self" -Target "$child"
same 'a self that is gone'    -Self "$gone" -Target "$child"
same 'jumps'                  -Self "$self" -Root "$above" -Jump "$child=$above" -Target "$child"
same 'the running call'       -Self "$self" -Root "$above" -Call
same 'a call without a root'  -Self "$self" -Root "$gone" -Call
same 'a described probe'      -Self "$self" -Describe "$child"
same 'a described gone one'   -Self "$self" -Describe "$gone"
same 'a described system one' -Self "$self" -Describe 4

exec {probe_in}>&-
wait
finish
