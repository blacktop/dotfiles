#!/bin/bash
# Hand a Claude or Codex hook event ($1 names the agent) to Tether. Its CLI must
# run from inside the signed app bundle; a host without the app skips the hook.
set -eu
tether=/Applications/Tether.app/Contents/MacOS/tether-cli
[ -x "$tether" ] || exit 0
exec "$tether" hook "$@"
