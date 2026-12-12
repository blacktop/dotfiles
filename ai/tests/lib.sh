# shellcheck shell=sh
# Sourced by each shell test: sets `root` to the repository and `scratch` to a
# private directory that is removed on exit, and on HUP, INT or TERM with the
# conventional status.
# shellcheck disable=SC2034 # used by the test that sources this file
root=$(CDPATH='' cd -- "$(dirname "$0")/../.." && pwd)
scratch=$(mktemp -d "${TMPDIR:-/tmp}/$(basename "$0" .sh).XXXXXX")
scratch=$(CDPATH='' cd -- "$scratch" && pwd -P)
trap 'rm -rf "$scratch"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
