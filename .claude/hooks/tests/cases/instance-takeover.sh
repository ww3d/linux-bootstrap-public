#!/usr/bin/env bash
#
# Hook suite section: the tests of the orchestrator's takeover list (instance/tests/takeover-tests.sh),
# so that the full run reaches them (ww3d/playbook#688). A repo without instance/ has nothing to run.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tests="$here/../../../../instance/tests/takeover-tests.sh"
[ ! -f "$tests" ] || exec bash "$tests"
# shellcheck source=SCRIPTDIR/../harness.sh
. "$here/../harness.sh"
ok "no instance/ in this repo" skipped
finish
