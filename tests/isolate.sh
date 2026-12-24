# shellcheck shell=bash
# isolate.sh — sourced by the tests, never run on its own
#
# Moves the test into a private mount namespace where every directory the
# scripts write to is a copy or empty, and replaces the commands that would
# reach the system or the network. The host never sees a change.
set -euo pipefail
set +h # stubs come and go, so look a command up every time

[[ $EUID -eq 0 ]] || { echo "must run as root (mounts)" >&2; exit 1; }
if [[ -z "${TEST_NS:-}" ]]; then
    exec env TEST_NS=1 unshare --mount "$0" "$@"
fi

# Read by the test files
# shellcheck disable=SC2034
REPO=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT
# A copy, because the repo itself disappears below the empty /opt or /root when
# it is cloned there
mkdir "$WORK/repo"
cp -a "$REPO"/{bootstrap,scripts,templates,tests} "$WORK/repo"
REPO="$WORK/repo"
FAILED=0
PASSED=0

# stub NAME [BODY]: replaces a command; without BODY it succeeds silently
stub() {
    printf '#!/bin/bash\n%s\n' "${2:-exit 0}" > "$WORK/bin/$1"
    chmod +x "$WORK/bin/$1"
}

# new_case NAME: fresh directories and default stubs
new_case() {
    CASE=$1
    ERRORS=()
    OUT=""
    local dir
    for dir in /etc /root /opt /run /usr/local/bin /var/log /var/backups; do
        # Recursive: a running host has mounts such as /run/lock below it.
        # Lazy: the test may have been started from inside the folder.
        ! mountpoint -q "$dir" || umount --recursive --lazy "$dir"
        mkdir -p "$WORK/$CASE$dir" "$dir"
        [[ "$dir" != /etc ]] || cp -a /etc/. "$WORK/$CASE/etc"
        mount --bind "$WORK/$CASE$dir" "$dir"
    done
    mkdir -m 1777 /run/lock
    rm -rf "${WORK:?}/bin"
    mkdir "$WORK/bin"
    stub systemctl
    stub apt-get
    stub dpkg
    PATH="$WORK/bin:${PATH#"$WORK/bin:"}"
}

# load_script FILE: defines the functions of a script without running it
load_script() {
    # shellcheck source=/dev/null
    source <(sed '/^main "\$@"$/d' "$1")
}

# run COMMAND...: collects output in OUT and the exit code in STATUS
run() {
    STATUS=0
    set +e
    OUT=$(set -e; "$@" 2>&1)
    STATUS=$?
    set -e
}

# check DESCRIPTION COMMAND...: the command must succeed
check() {
    local what=$1
    shift
    "$@" >/dev/null 2>&1 || ERRORS+=("$what")
}

check_not() {
    local what=$1
    shift
    ! "$@" >/dev/null 2>&1 || ERRORS+=("$what")
}

says() { grep -qF -- "$1" <<<"$OUT" || ERRORS+=("output lacks: $1"); }
succeeds() { [[ "$STATUS" -eq 0 ]] || ERRORS+=("exit code $STATUS"); }
fails() { [[ "$STATUS" -ne 0 ]] || ERRORS+=("exit code 0"); }

finish_case() {
    if [[ ${#ERRORS[@]} -eq 0 ]]; then
        PASSED=$((PASSED + 1))
        echo "ok      $CASE"
        return
    fi
    FAILED=$((FAILED + 1))
    echo "FAILED  $CASE"
    printf '          %s\n' "${ERRORS[@]}"
    printf '          | %s\n' "${OUT//$'\n'/$'\n'          | }"
}

# Runs every function named test_*, each as its own case
run_tests() {
    local t
    for t in $(compgen -A function test_); do
        new_case "${t#test_}"
        "$t"
        finish_case
    done
    printf '\n%d passed, %d failed\n' "$PASSED" "$FAILED"
    [[ "$FAILED" -eq 0 ]]
}
