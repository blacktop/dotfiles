#!/bin/bash
set -euo pipefail

# Claude Notification and StopFailure hook. Every alert is a macOS notification
# naming the tmux pane (notify-pane.sh, which works in any terminal app) plus a
# phrase spoken by speak-alert.sh in the system voice, which keeps up under
# load, in turn with other speech. Notification and phrase are fixed text chosen
# from the event type; the prompt and tool input in the payload are never read,
# and the error text is only matched, never shown or spoken. Any failure exits
# quietly so the notifier cannot disturb a turn.
cooldown_seconds=60
mute_file="$HOME/.agents/notify-mute"

input=$(cat)
key=$(jq -r '"\(.hook_event_name // ""):\(.notification_type // .error // "")"' <<<"$input") || exit 0
# Claude reports a spent usage allowance as the same rate_limit type as a busy
# API. Only its error text tells them apart, and waiting does not fix this one.
if [ "$key" = 'StopFailure:rate_limit' ] &&
	grep -qiE 'hit your|usage limit|limit reached|resets ' <<<"$(
		jq -r '"\(.last_assistant_message // "") \(.error_details // "")"' <<<"$input"
	)"; then
	key='StopFailure:usage_limit'
fi
session=$(jq -r '.session_id // ""' <<<"$input" | tr -cd 'A-Za-z0-9_-') || exit 0

case "$key" in
Notification:permission_prompt)
	slot='approval' body='Needs approval' spoken='needs approval'
	;;
Notification:elicitation_dialog | Notification:elicitation_url_dialog)
	slot='mcp-input' body='An MCP server needs input'
	spoken='has an MCP server waiting for input'
	;;
Notification:agent_needs_input)
	slot='agent-input' body='A background agent needs input'
	spoken='has a background agent waiting for input'
	;;
StopFailure:usage_limit)
	slot='failure' body='Turn stopped: usage limit reached'
	spoken='stopped because the usage limit is reached'
	;;
StopFailure:rate_limit | StopFailure:overloaded | StopFailure:server_error)
	slot='failure' body='Turn stopped: the API is busy'
	spoken='stopped because the API is busy'
	;;
StopFailure:authentication_failed | StopFailure:oauth_org_not_allowed | \
	StopFailure:billing_error | StopFailure:account_on_hold)
	slot='failure' body='Turn stopped: sign-in or billing problem'
	spoken='stopped on a sign-in or billing problem'
	;;
StopFailure:*)
	slot='failure' body='Turn ended with an API error'
	spoken='stopped on an API error'
	;;
*)
	exit 0
	;;
esac

case "$(basename "${CLAUDE_CONFIG_DIR:-}")" in
.claude-team) title='Claude Team' ;;
.claude-ddb) title='Claude DDB' ;;
*) title='Claude' ;;
esac

# One alert per session and slot within the cooldown.
state_dir="${TMPDIR:-/tmp}/agents-notify-$(id -u)"
mkdir -m 700 "$state_dir" 2>/dev/null || true
[[ -d "$state_dir" && -O "$state_dir" && ! -L "$state_dir" ]] || exit 0
stamp="$state_dir/${session:-unknown}.$slot"
now=$(date +%s)
last=$(cat "$stamp" 2>/dev/null || true)
[[ "$last" =~ ^[0-9]+$ ]] || last=0
((now - last >= cooldown_seconds)) || exit 0
printf '%s\n' "$now" >"$stamp" || exit 0

script_dir=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
# Detached: the phrase waits for its turn and takes seconds to say, and the
# banner must not wait for it.
if [[ ! -e "$mute_file" ]] && command -v say >/dev/null 2>&1; then
	bash "$script_dir/speak-alert.sh" "$title $spoken" </dev/null >/dev/null 2>&1 &
fi
bash "$script_dir/notify-pane.sh" claude "$body" <<<"$input" || exit 0
