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

run_tests
