#!/bin/bash
set -euo pipefail

# Claude Code PreToolUse hook for Bash. Blocks force-adding ignored files;
# the user can still run git add -f intentionally outside the agent.

input=$(cat)
cmd=$(printf '%s' "$input" | jq -r '.tool_input.command // empty')

[[ -z "$cmd" ]] && exit 0

command_prefix='(^|;[[:space:]]*|&&[[:space:]]*|[|][|][[:space:]]*|[|][[:space:]]*)'
git_add_force_re="${command_prefix}git[[:space:]]+add([^;&|]*)--force"
git_add_force_re+='|'"${command_prefix}"'git[[:space:]]+add([^;&|]*)[[:space:]]-f([[:space:]]|$)'

if printf '%s\n' "$cmd" | grep -qiE "$git_add_force_re"; then
	printf 'BLOCKED: git add -f/--force is not allowed from Claude Code: ignored files stay ignored. Use plain git add; if ignored content belongs in the repo, write it to a tracked path and say why. Never ask to track docs/.ai/.\n' >&2
	exit 2
fi

exit 0
