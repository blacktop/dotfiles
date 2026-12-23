#!/bin/sh
# Install the launcher from rexurrect plugin 0.4.0 (fd762f8) plus the Codex grant
# for a linked worktree's Git directories and the dedicated GitHub token for
# Codex. It reports to Rex only with the hooks of plugin 0.4.0, so switch both
# together.
set -eu
script_dir=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
destination_root=${1:-$HOME}
source="$script_dir/rexurrect-launch"
target="$destination_root/.local/bin/rexurrect-launch"

# Report whether the installed launcher is one this repository committed, or the
# unmodified upstream one from v0.2.0-v0.3.1.
shipped() {
	blob=$(git -C "$script_dir" hash-object -- "$target") || return 1
	[ "$blob" != 73db86762237fffdf057db68ba7dc456273ff0c7 ] || return 0
	git -C "$script_dir" log --format= --raw --no-abbrev -- rexurrect-launch | grep -q " $blob "
}

mkdir -p "$destination_root/.local/bin"
if ! { [ -x "$target" ] && cmp -s "$source" "$target"; }; then
	[ ! -L "$target" ] || {
		printf 'Kept custom rexurrect-launch symlink: %s\n' "$target" >&2
		exit 1
	}
	if [ -e "$target" ] && ! cmp -s "$source" "$target" && ! shipped; then
		printf 'Kept custom rexurrect-launch file: %s\n' "$target" >&2
		exit 1
	fi
	install -m 0755 "$source" "$target"
fi

# These former dotfiles helpers are no longer called. Remove only our links.
function_source=$(CDPATH='' cd -- "$script_dir/../fish/functions" && pwd)
for name in _rexurrect_codex _rexurrect_claude; do
	target="$destination_root/.config/fish/functions/$name.fish"
	if [ -L "$target" ] && [ "$(readlink "$target")" = "$function_source/$name.fish" ]; then
		rm "$target"
	fi
done
