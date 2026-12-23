#!/bin/sh
set -eu

binary=$(command -v rex || true)
destination="$HOME/.local/bin/rex"
[ -n "$binary" ] || [ ! -x "$destination" ] || binary=$destination

if [ -n "$binary" ]; then
	printf 'Using Rex CLI at %s\n' "$binary"
else
	for candidate in \
		'/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex' \
		'/Applications/Rex Beta.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex' \
		'/Applications/Rex Beta.app/Contents/Helpers/Rex Server.app/Contents/MacOS/rex'; do
		[ -x "$candidate" ] || continue
		binary=$candidate
		break
	done
	if [ -z "$binary" ]; then
		printf 'Rex is not installed; skipping setup.\n'
		exit 0
	fi
	# A link left behind when the Rex app was renamed or removed points nowhere.
	if [ -L "$destination" ] && [ ! -e "$destination" ]; then
		ln -sfn "$binary" "$destination"
		printf 'Updated Rex CLI link at %s\n' "$destination"
	elif [ -e "$destination" ] || [ -L "$destination" ]; then
		printf 'Kept existing %s; it is not an available Rex CLI.\n' "$destination"
		exit 0
	else
		mkdir -p "$HOME/.local/bin"
		ln -s "$binary" "$destination"
		printf 'Linked Rex CLI at %s\n' "$destination"
	fi
fi

# Rex owns these files. Its installer preserves unrelated hooks and is safe to
# rerun when the app updates or a new account profile appears.
for variant in claude claude-ddb claude-team; do
	profile="$HOME/.$variant"
	[ -d "$profile" ] || continue
	env CLAUDE_CONFIG_DIR="$profile" "$binary" skill setup --agent claude
done
for variant in codex codex-team codex-api; do
	profile="$HOME/.$variant"
	[ -d "$profile" ] || continue
	env CODEX_HOME="$profile" "$binary" skill setup --agent codex
done

# A machine with Rex rules of its own keeps its file.
source=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)/init.lua
config="$HOME/.config/rex/init.lua"
if [ -e "$config" ] && [ ! -L "$config" ] && ! cmp -s "$source" "$config"; then
	printf 'Kept existing %s; it differs from %s.\n' "$config" "$source"
	exit 0
fi
mkdir -p "$HOME/.config/rex"
ln -sfn "$source" "$config"
printf 'Linked Rex configuration at %s\n' "$config"
# An error anywhere in this file makes Rex trust none of its resume rules.
if ! report=$("$binary" config check "$config" 2>&1); then
	printf 'Rex rejects %s:\n%s\n' "$config" "$report" >&2
	exit 1
fi
