#!/bin/sh
set -eu
# shellcheck source=ai/tests/lib.sh
. "$(dirname "$0")/lib.sh"
sync() { sh "$root/ai/sync-antigravity.sh" "$1"; }
allow() { jq -c '.permissions.allow' "$1/.gemini/antigravity-cli/settings.json"; }
# The tracked allow rules as sync renders them for a home.
tracked() {
	jq -c --arg home "$1" '.permissions.allow | map(gsub("\\$\\{HOME\\}"; $home)) | sort' \
		"$root/ai/antigravity/settings.json"
}

# A host without agy gets nothing.
mkdir "$scratch/none"
sync "$scratch/none"
[ ! -e "$scratch/none/.gemini" ]

# A new machine gets the hooks and only the tracked settings, with file rules
# naming its own home.
home="$scratch/new"
mkdir -p "$home/.gemini"
sync "$home"
settings="$home/.gemini/antigravity-cli/settings.json"
cmp "$root/ai/antigravity/hooks.json" "$home/.gemini/config/hooks.json"
[ "$(allow "$home")" = "$(tracked "$home")" ]
[ "$(jq -c keys "$settings")" = "$(jq -c keys "$root/ai/antigravity/settings.json")" ]
jq -e --arg ssh "read_file($home/.ssh)" '.permissions.deny | index($ssh)' "$settings" >/dev/null
# shellcheck disable=SC2016
if grep -qF '${HOME}' "$settings"; then
	echo 'FAIL: unrendered ${HOME} placeholder' >&2
	exit 1
fi
[ "$(stat -f %Lp "$settings")" = 600 ]

# An existing machine keeps its trusted folders and its own allow rules.
home="$scratch/existing"
mkdir -p "$home/.gemini/antigravity-cli"
printf '%s\n' '{"permissions":{"allow":["command(git)","command(rex)"],
	"ask":["command(git worktree remove)"],"deny":["command(rm)"]},
	"trustedWorkspaces":["/work/oxidiff"],"colorScheme":"tokyo night","enableTerminalSandbox":false}' \
	>"$home/.gemini/antigravity-cli/settings.json"
sync "$home"
settings="$home/.gemini/antigravity-cli/settings.json"
[ "$(jq -c '.trustedWorkspaces' "$settings")" = '["/work/oxidiff"]' ]
[ "$(jq -r '.colorScheme' "$settings")" = 'tokyo night' ]
# The tracked sandbox setting wins over the machine's.
jq -e '.enableTerminalSandbox' "$settings" >/dev/null
jq -e '.permissions.deny | index("command(rm)") and index("command(git push)")' "$settings" >/dev/null
# A retired rule leaves the installed file.
jq -e '.permissions.ask | index("command(git worktree remove)") | not' "$settings" >/dev/null
[ "$(allow "$home")" = "$(jq -c --argjson tracked "$(tracked "$home")" '$tracked + ["command(git)"] | unique' -n)" ]

# A rerun changes nothing.
cp "$settings" "$scratch/before"
sync "$home"
cmp "$scratch/before" "$settings"

# Broken JSON stops the sync and is left for agy's own error screen.
printf '{"permissions":\n' >"$settings"
cp "$settings" "$scratch/broken"
if sync "$home" 2>/dev/null; then
	echo 'FAIL: broken settings accepted' >&2
	exit 1
fi
cmp "$scratch/broken" "$settings"
[ -z "$(find "$home/.gemini/antigravity-cli" -name 'settings.json.*')" ]

printf '%s\n' 'PASS: no agy, new machine, home paths rendered, existing settings kept, retired rules, rerun, broken JSON'
