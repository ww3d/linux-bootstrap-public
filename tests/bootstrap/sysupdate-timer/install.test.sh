#!/usr/bin/env bash
# install.test.sh — tests for sysupdate-timer/bootstrap.sh
#
# Usage (as root): tests/bootstrap/sysupdate-timer/install.test.sh
# shellcheck source=tests/isolate.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../isolate.sh"

test_exported_cdpath_does_not_matter() {
    cd "$REPO"
    export CDPATH=.
    run bootstrap/sysupdate-timer/bootstrap.sh
    unset CDPATH
    succeeds
    check "sysupdate not installed" test -x /usr/local/bin/sysupdate
}

test_second_run_works_with_the_install_of_ubuntu() {
    # Like uutils coreutils: cannot replace a file from /dev/stdin
    # shellcheck disable=SC2016
    stub install '[[ "$*" != *" /dev/stdin "* || ! -e "${@: -1}" ]] || { echo "install: No such file or directory" >&2; exit 1; }
        exec /usr/bin/install "$@"'
    mkdir -p /etc/systemd/system
    run "$REPO/bootstrap/sysupdate-timer/bootstrap.sh"
    succeeds
    echo changed > /etc/systemd/system/sysupdate.timer
    run "$REPO/bootstrap/sysupdate-timer/bootstrap.sh"
    succeeds
    check "timer not written" grep -q OnUnitActiveSec /etc/systemd/system/sysupdate.timer
}

test_link_to_the_repo_is_replaced_with_the_install_of_ubuntu() {
    # Like uutils coreutils: refuses to replace a link to the source
    # shellcheck disable=SC2016
    stub install '[[ ! "${@: -2:1}" -ef "${@: -1}" ]] || { echo "install: are the same file" >&2; exit 1; }
        exec /usr/bin/install "$@"'
    mkdir -p /etc/systemd/system
    ln -s "$REPO/scripts/sysupdate" /usr/local/bin/sysupdate
    run "$REPO/bootstrap/sysupdate-timer/bootstrap.sh"
    succeeds
    check_not "still a link" test -L /usr/local/bin/sysupdate
    check "sysupdate not installed" test -x /usr/local/bin/sysupdate
    check "repo file changed" cmp "$REPO/scripts/sysupdate" /usr/local/bin/sysupdate
    check "leftovers" test "$(ls /usr/local/bin)" = sysupdate
}

test_masked_unit_stays_masked() {
    # /dev is the one of the host
    stub chown
    stub chmod
    mkdir -p /etc/systemd/system
    local unit
    for unit in sysupdate.service sysupdate.timer; do
        ln -sf /dev/null "/etc/systemd/system/$unit"
        run "$REPO/bootstrap/sysupdate-timer/bootstrap.sh"
        fails
        says "$unit is masked"
        check "$unit not masked anymore" test "/etc/systemd/system/$unit" -ef /dev/null
        rm "/etc/systemd/system/$unit"
    done
}

run_tests
