#!/usr/bin/env bash
# The token mask of the hooks that load a library (lib/cut.sh, lib/restore.sh); restore-compact-state.sh and
# save-compact-state.sh keep the same expression of their own, as they run before any library is loaded.
cut_mask() {
  sed -E -e 's/(gh[pousr]_)[A-Za-z0-9]{20,}/\1[masked]/g' -e 's/github_pat_[A-Za-z0-9_]{20,}/github_pat_[masked]/g' \
    -e 's/(sk-(ant-)?)[A-Za-z0-9_-]{20,}/\1[masked]/g' -e 's/(xox[abprs]-)[A-Za-z0-9-]{10,}/\1[masked]/g' \
    -e 's/AKIA[0-9A-Z]{16}/AKIA[masked]/g' -e 's/(glpat-)[A-Za-z0-9_-]{20,}/\1[masked]/g' \
    -e 's/([Bb][Ee][Aa][Rr][Ee][Rr][[:space:]]+)[A-Za-z0-9._~+\/=-]{20,}/\1[masked]/g'
}
