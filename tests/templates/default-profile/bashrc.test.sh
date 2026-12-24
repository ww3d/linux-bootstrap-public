#!/usr/bin/env bash
# bashrc.test.sh — tests for the prompt of templates/default-profile/.bashrc
#
# Usage (as root): tests/templates/default-profile/bashrc.test.sh
# shellcheck source=tests/isolate.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../isolate.sh"

# prompt TERM: prints the prompt an interactive shell gets in this terminal
prompt() {
    # shellcheck disable=SC2016
    TERM=$1 bash --norc -ic 'source "$1"; printf "%s\n" "$PS1"' bash \
        "$REPO/templates/default-profile/.bashrc" 2>/dev/null
}

test_modern_terminals_get_colors_without_a_terminfo_entry() {
    stub tput 'exit 1'
    local term
    for term in alacritty xterm-kitty wezterm foot xterm-ghostty tmux-256color screen; do
        run prompt "$term"
        check "no colors in $term" grep -qF '[01;32m' <<<"$OUT"
    done
}

test_other_terminals_get_colors_if_tput_knows_them() {
    stub tput
    run prompt linux
    check "no colors" grep -qF '[01;32m' <<<"$OUT"
    stub tput 'exit 1'
    run prompt vt100
    check_not "colors" grep -qF '[01;32m' <<<"$OUT"
}

run_tests
