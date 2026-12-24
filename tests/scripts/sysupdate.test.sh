#!/usr/bin/env bash
# sysupdate.test.sh — tests for scripts/sysupdate
#
# Usage (as root): tests/scripts/sysupdate.test.sh
# shellcheck source=tests/isolate.sh
source "$(dirname "${BASH_SOURCE[0]}")/../isolate.sh"

SCRIPT="$REPO/scripts/sysupdate"

test_missing_package_lists_are_an_error() {
    # Without --error-on=any, apt-get reports success although nothing was fetched
    stub apt-get "echo \"\$*\" >> '$WORK/$CASE/apt'
        [[ \"\$*\" != *update* || \"\$*\" != *--error-on=any* ]]"
    run "$SCRIPT"
    fails
    says "package lists"
    # One broken source must not hold back the updates from the others
    check "upgrade left out" grep -q full-upgrade "$WORK/$CASE/apt"
}

test_interrupted_upgrade_is_finished_first() {
    stub dpkg "[[ \"\$*\" != *'--configure -a' ]] || touch '$WORK/$CASE/configured'"
    stub apt-get "[[ \"\$*\" != *full-upgrade* || -e '$WORK/$CASE/configured' ]]"
    run "$SCRIPT"
    succeeds
}

test_broken_package_does_not_stop_the_upgrade() {
    stub dpkg 'exit 1'
    stub apt-get "echo \"\$*\" >> '$WORK/$CASE/apt'; [[ \"\$*\" != *--fix-broken* ]]"
    run "$SCRIPT"
    succeeds
    says "still broken"
    check "no repair" grep -q -- '--fix-broken install' "$WORK/$CASE/apt"
    check "no upgrade" grep -q full-upgrade "$WORK/$CASE/apt"
}

test_other_users_cannot_block_the_updates() {
    # /run/lock is writable for everyone, so any user can hold a lock there
    exec 8>/run/lock/sysupdate.lock
    flock --nonblock 8
    run "$SCRIPT"
    exec 8>&-
    succeeds
}

test_second_run_at_the_same_time_is_refused() {
    exec 8>/run/sysupdate.lock
    flock --nonblock 8
    run "$SCRIPT"
    exec 8>&-
    check "exit code $STATUS" test "$STATUS" -eq 75
}

test_undisturbed_run_succeeds() {
    run "$SCRIPT"
    succeeds
    says "completed successfully"
}

run_tests
