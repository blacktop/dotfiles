#!/bin/sh
# Check how ai/sync-codex-config.sh merges our hooks into a profile's hooks.json.
set -eu
# shellcheck source=ai/tests/lib.sh
. "$(dirname "$0")/lib.sh"
profile="$scratch/home/.codex"
hooks="$profile/hooks.json"
mkdir -p "$scratch/bin" "$profile" "$scratch/home/.codex-team" "$scratch/home/.codex-api"

# Stand in for the validator; test-sync-codex-config.sh covers its verdict.
printf '#!/bin/sh\n' >"$scratch/bin/codex"
chmod +x "$scratch/bin/codex"
sync() {
	HOME="$scratch/home" PATH="$scratch/bin:$PATH" sh "$root/ai/sync-codex-config.sh"
}
# Print "event:group:handler command", the positions that trust entries name.
positions() {
	jq -r '.hooks | to_entries[] | .key as $event | .value | to_entries[]
		| .key as $group | .value.hooks | to_entries[]
		| "\($event):\($group):\(.key) \(.value.command)"' "$1"
}
ours=$(sed "s|\${HOME}|$scratch/home|g" "$root/ai/codex/hooks.json" >"$scratch/ours.json" &&
	positions "$scratch/ours.json" | sort)

# One profile has Rex's hooks, an old and a moved copy of ours, and a user's hook
# that shares a group with ours. The others have an empty file and none.
cat >"$hooks" <<JSON
{
  "description": "kept",
  "hooks": {
    "SessionStart": [{"hooks": [{"type": "command", "command": "rex hook start"}]}],
    "Stop": [{"hooks": [{"type": "command", "command": "bash $scratch/home/.agents/hooks/retired.sh"}]}],
    "PreToolUse": [
      {"matcher": "^Read$", "hooks": [{"type": "command", "command": "user-hook"}]},
      {"matcher": "^Bash$", "hooks": [
        {"type": "command", "command": "bash \"$scratch/home/.codex/hooks/block-dangerous-command.sh\" old"},
        {"type": "command", "command": "shares-our-group"}
      ]}
    ]
  }
}
JSON
: >"$scratch/home/.codex-team/hooks.json"
sync >"$scratch/output"
[ "$(grep -c 'hooks.json$' "$scratch/output")" = 3 ]

# Ours come first in every event, so that their positions match the trust entries.
for name in codex codex-team codex-api; do
	positions "$scratch/home/.$name/hooks.json" | sort >"$scratch/installed"
	printf '%s\n' "$ours" | while IFS= read -r line; do
		grep -qxF -- "$line" "$scratch/installed"
	done
	[ "$(stat -f %Lp "$scratch/home/.$name/hooks.json")" = 600 ]
	[ "$(grep -c "^\[hooks.state.\"$scratch/home/.$name/hooks.json:" "$scratch/home/.$name/config.toml")" = \
		"$(printf '%s\n' "$ours" | wc -l | tr -d ' ')" ]
	if grep -q '^\[\[hooks\.' "$scratch/home/.$name/config.toml"; then exit 1; fi
done
[ "$(positions "$scratch/home/.codex-api/hooks.json" | sort)" = "$ours" ]
[ "$(positions "$scratch/home/.codex-team/hooks.json" | sort)" = "$ours" ]

# Hooks from other programs stay, and old copies of ours go with their empty groups.
positions "$hooks" >"$scratch/installed"
grep -qxF 'SessionStart:0:0 rex hook start' "$scratch/installed"
grep -qxF 'PreToolUse:2:0 user-hook' "$scratch/installed"
grep -qxF 'PreToolUse:3:0 shares-our-group' "$scratch/installed"
[ "$(wc -l <"$scratch/installed" | tr -d ' ')" = 7 ]
jq -e '.description == "kept" and (.hooks | has("Stop") | not)' "$hooks" >/dev/null

# A repeat run changes nothing and reports nothing.
[ -z "$(sync)" ]

# A file that cannot be read as JSON stops the sync and leaves the profile alone.
printf '{"hooks": ' >"$hooks"
printf 'model = "edited"\n' >"$profile/config.toml"
result=0
sync >/dev/null 2>"$scratch/stderr" || result=$?
[ "$result" = 1 ]
grep -qF "Could not merge hooks into $hooks" "$scratch/stderr"
[ "$(cat "$hooks")" = '{"hooks": ' ]
[ "$(cat "$profile/config.toml")" = 'model = "edited"' ]
[ -z "$(find "$profile" -name '.config.*')" ]

printf 'PASS: hook order and trust, kept hooks, replaced copies, idempotence and unreadable JSON\n'
