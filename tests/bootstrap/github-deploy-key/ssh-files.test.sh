#!/usr/bin/env bash
# ssh-files.test.sh — tests for github-deploy-key/bootstrap.sh
#
# Usage (as root): tests/bootstrap/github-deploy-key/ssh-files.test.sh
#
# Needs: openssh-client
# shellcheck source=tests/isolate.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../isolate.sh"

# The script insists on a terminal. GitHub is a stub that knows the key.
deploy_key() {
    stub ssh 'echo "Hi! You have successfully authenticated"'
    run script --quiet --return --command "$REPO/bootstrap/github-deploy-key/bootstrap.sh" /dev/null
}

test_host_keys_from_the_network_are_not_trusted() {
    stub ssh-keyscan 'echo "github.com ssh-ed25519 AAAAattacker"'
    deploy_key
    succeeds
    check_not "key of the attacker pinned" grep -q attacker /root/.ssh/known_hosts
    # https://docs.github.com/en/authentication/keeping-your-account-and-data-secure/githubs-ssh-key-fingerprints
    local fingerprints
    fingerprints=$(ssh-keygen -lf /root/.ssh/known_hosts | awk '{ print $2 }' | sort) || true
    check "wrong fingerprints: $fingerprints" test "$fingerprints" = "SHA256:+DiY3wvvV6TuJJhbpZisF/zLDA0zPMSvHdkr4UvCOqU
SHA256:p2QAMXNIC1TJYWeIOttrVc98/R1BUFWu3/LiyKgUfQM
SHA256:uNiVztksCsDhcc0u9e8BujQXVUpKZIDTMczCvj3tD2s"
}

test_foreign_host_key_of_an_earlier_run_is_replaced() {
    mkdir /root/.ssh
    ssh-keygen -q -t ed25519 -N '' -f "$WORK/attacker"
    {
        echo "nas $(cut -d ' ' -f 1,2 "$WORK/attacker.pub")"
        echo "github.com $(cut -d ' ' -f 1,2 "$WORK/attacker.pub")"
    } > /root/.ssh/known_hosts
    deploy_key
    succeeds
    check "own entry is lost" grep -q '^nas ' /root/.ssh/known_hosts
    check "not 3 github.com keys" test "$(grep -c '^github.com ' /root/.ssh/known_hosts)" -eq 3
    check_not "foreign key kept" grep -qF "github.com $(cut -d ' ' -f 1,2 "$WORK/attacker.pub")" /root/.ssh/known_hosts
    cp /root/.ssh/known_hosts "$WORK/before"
    deploy_key
    check "second run changed known_hosts" cmp "$WORK/before" /root/.ssh/known_hosts
}

test_known_hosts_without_final_newline_keeps_its_last_line() {
    stub ssh-keyscan 'echo "github.com ssh-ed25519 AAAAsomething"'
    mkdir /root/.ssh
    printf 'nas ssh-ed25519 AAAAmine' > /root/.ssh/known_hosts
    deploy_key
    succeeds
    check "last line damaged" grep -qx 'nas ssh-ed25519 AAAAmine' /root/.ssh/known_hosts
}

test_config_below_a_damaged_block_is_kept() {
    stub ssh-keyscan 'echo "github.com ssh-ed25519 AAAAsomething"'
    deploy_key
    sed -i '/^# <<< linux-bootstrap/d' /root/.ssh/config
    printf '\nHost nas\n    User me\n' >> /root/.ssh/config
    cp /root/.ssh/config "$WORK/before"
    deploy_key
    fails
    says "end marker"
    check "config changed" cmp "$WORK/before" /root/.ssh/config
}

test_second_run_keeps_config_around_the_block() {
    mkdir /root/.ssh
    printf 'Host above\n    User me\n' > /root/.ssh/config
    deploy_key
    printf '\nHost below\n    User me\n' >> /root/.ssh/config
    deploy_key
    succeeds
    check "entry above is lost" grep -qx 'Host above' /root/.ssh/config
    check "entry below is lost" grep -qx 'Host below' /root/.ssh/config
    check "not exactly one block" test "$(grep -c '^Host github.com$' /root/.ssh/config)" -eq 1
    cp /root/.ssh/config "$WORK/before"
    deploy_key
    check "third run changed the config" cmp "$WORK/before" /root/.ssh/config
}

run_tests
