#!/usr/bin/env bash
# isolate.test.sh — tests for the shared test setup
#
# Usage (as root): tests/isolate.test.sh
#
# Needs: the packages of bootstrap/debian-host/data-disk.test.sh
# shellcheck source=tests/isolate.sh
source "$(dirname "${BASH_SOURCE[0]}")/isolate.sh"

# from_clone FOLDER TEST [ARGUMENT...]: runs a test file from a clone in FOLDER
from_clone() {
    local clone="$1/linux-bootstrap" test=$2
    shift 2
    mkdir "$clone"
    cp -a "$REPO/." "$clone"
    cd "$clone"
    env --unset=TEST_NS "tests/$test" "$@"
}

test_tests_run_from_a_clone_in_opt() {
    run from_clone /opt bootstrap/sysupdate-timer/install.test.sh
    succeeds
}

test_tests_run_from_a_clone_in_the_home_of_root() {
    run from_clone /root bootstrap/sysupdate-timer/install.test.sh
    succeeds
}

test_data_disk_test_takes_the_script_to_test() {
    echo 'step_data_disk() { echo "this is the given script"; }' > /root/given.sh
    run from_clone /opt bootstrap/debian-host/data-disk.test.sh /root/given.sh
    fails
    says "this is the given script"
}

run_tests
