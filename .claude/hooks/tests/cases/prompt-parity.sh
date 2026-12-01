#!/usr/bin/env bash
# Hook suite section: pb-hook prompt answers like the bash rule gate on a typed skill start (ww3d/playbook#734)
# Run alone: bash .claude/hooks/tests/cases/prompt-parity.sh [section ...]
#   all sections: bash .claude/hooks/tests/run-tests.sh
# shellcheck source=SCRIPTDIR/../parity.sh
. "$(dirname "${BASH_SOURCE[0]}")/../parity.sh" prompt "$@"
