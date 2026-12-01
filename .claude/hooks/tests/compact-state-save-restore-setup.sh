#!/usr/bin/env bash
# Shared setup of the compact-state-save-restore hook suite sections, sourced after harness.sh.
# shellcheck shell=bash
# shellcheck disable=SC2154 # fix comes from harness.sh
# shellcheck disable=SC2034 # cs_eight and cs_five are read by the sections

# The state cache of session-state.sh stays in the section's own folder.
export STATE_CACHE_DIR="$fix/state-cache"
cs_heads() { grep '^## ' "$1" 2>/dev/null | tr -d '\r' | tr '\n' '|'; } # file -> its section headings, each ending in |
cs_eight='## Step and todos|## Rule files to reread|## History without a carrier|## Carriers changed since checked|'
cs_eight+="## The maintainer's sentences since the cursor|## Messages of other sessions since the cursor|"
cs_eight+='## Helper results since the cursor|## Tool additions|'
# The read file restore.md: five sections under its head (lib/restore.sh); the eight stand in restore-all.md.
cs_five="## Step and todos|## Rule files to reread|## The maintainer's sentences since the cursor|## Open entries|## Reference|"
# A file where a hook expects a folder to write to.
: > "$fix/cs-not-a-dir"
