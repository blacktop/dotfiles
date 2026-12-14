#!/bin/sh
# Install the Antigravity CLI's global hooks and merge the tracked settings into
# the ones agy keeps, under HOME or under $1. Does nothing until ~/.gemini exists.
set -eu
script_dir=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
home=${1:-$HOME}
[ -d "$home/.gemini" ] || exit 0

# The repository owns the global hooks file.
mkdir -p "$home/.gemini/config" "$home/.gemini/antigravity-cli"
cp "$script_dir/antigravity/hooks.json" "$home/.gemini/config/hooks.json"

# agy saves trusted folders and "always allow" answers in the same file, so the
# tracked keys are merged in and the rules from both sides are kept. agy matches
# file rules against absolute paths, so ${HOME} in a tracked rule is rendered.
settings="$home/.gemini/antigravity-cli/settings.json"
[ -s "$settings" ] || printf '{}\n' >"$settings"
# Rules the repository dropped, removed from the installed list that held them.
# shellcheck disable=SC2016 # the literal ${HOME} placeholder.
retired='{"ask": ["command(git worktree remove)"], "deny": ["read_file(${HOME}/.npm)"]}'
# shellcheck disable=SC2016 # jq variables and the literal ${HOME} placeholder.
merged=$(jq -s --arg home "$home" --argjson retired "$retired" '
	def render: walk(if type == "string" then gsub("\\$\\{HOME\\}"; $home) else . end);
	.[0] as $installed | (.[1] | render) as $repo | ($retired | render) as $retired
	| reduce ("allow", "ask", "deny") as $list ($installed * $repo;
		.permissions[$list] = (($installed.permissions[$list] // []) - ($retired[$list] // [])
			+ $repo.permissions[$list] | unique))' \
	"$settings" "$script_dir/antigravity/settings.json")
temporary=$(mktemp "$settings.XXXXXX")
printf '%s\n' "$merged" >"$temporary"
chmod 600 "$temporary"
mv -f "$temporary" "$settings"
