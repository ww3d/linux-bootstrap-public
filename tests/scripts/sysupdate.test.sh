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

test_undisturbed_run_succeeds() {
    run "$SCRIPT"
    succeeds
    says "completed successfully"
}

run_tests
