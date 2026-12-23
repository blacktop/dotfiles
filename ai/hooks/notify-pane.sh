#!/bin/bash
set -euo pipefail

# Claude, Codex and Antigravity hook: post a macOS notification naming the
# terminal pane an agent runs in, so a spoken alert heard from another room can
# be traced to its pane.
#
#   notify-pane.sh claude|codex|agy [MESSAGE]
#
# The hook JSON arrives on stdin. MESSAGE defaults to the text an mcp-tts call
# spoke: tool_input.text, or for agy, whose MCP calls all go through
# call_mcp_tool, toolCall.args.Arguments.text when ServerName is mcp-tts.
# A click goes to the agent's Rex block or tmux pane. Claude, agy and a Codex that
# rexurrect-launch started name their own block through REX_BLOCK once process
# ancestry confirms it; otherwise a unique Rexurrect receipt wins, then the tmux
# pane. Codex's shared daemon environment does not prove pane ownership;
# ambiguous matches are never guessed.
max_message_chars=240
max_details_bytes=$((8 * 1024 * 1024))

family=${1:-}
case "$family" in
claude | codex | agy) ;;
*)
	printf 'usage: notify-pane.sh claude|codex|agy [MESSAGE]\n' >&2
	exit 1
	;;
esac
command -v voice-notify >/dev/null 2>&1 || exit 0

input=$(cat)
field() { jq -r --arg name "$1" '.[$name] // empty' <<<"$input"; }
if [[ -n "${2:-}" ]]; then
	details=$2
else
	# The sentinel preserves trailing newlines through command substitution.
	details=$(jq -j '(.tool_input.text //
		(.toolCall.args | select(.ServerName? == "mcp-tts") | .Arguments.text) // empty), "."' <<<"$input")
	details=${details%.}
fi
message=$(tr -s '[:space:]' ' ' <<<"$details" | sed 's/^ //; s/ $//')
[[ -n "$message" ]] || exit 0
((${#message} <= max_message_chars)) || message="${message:0:max_message_chars-1}…"
# Voice rejects oversized Details without posting. Keep the short notification.
details_bytes=$(printf '%s' "$details" | wc -c)
((details_bytes <= max_details_bytes)) || details=$message
if [[ "$family" == agy ]]; then
	cwd=$(jq -r '.workspacePaths[0] // empty' <<<"$input")
	conversation=$(field conversationId)
	transcript=$(field transcriptPath)
else
	cwd=$(field cwd)
	conversation=$(field session_id)
	transcript=$(field transcript_path)
fi
session=$(printf '%s' "$conversation" | tr -cd 'A-Za-z0-9_-')

# The config directory names the account: ~/.claude-ddb/projects/…, ~/.codex-team/sessions/….
if [[ "$family" == claude ]]; then
	config=${transcript%%/projects/*}
	config=${config:-${CLAUDE_CONFIG_DIR:-}}
else
	config=${transcript%%/sessions/*}
	config=${config:-${CODEX_HOME:-}}
fi
case "$family:$(basename "${config:-none}")" in
claude:.claude-team) label='Claude Team' ;;
claude:.claude-ddb) label='Claude DDB' ;;
claude:*) label='Claude' ;;
codex:.codex-team) label='Codex Team' ;;
codex:.codex-api) label='Codex API' ;;
codex:*) label='Codex' ;;
agy:*) label='Antigravity' ;;
esac
project=$(basename "${cwd:-unknown}")

# Rex targets come only from a block this agent is proven to run in or from
# Rexurrect's configured local endpoint. Inherited Rex context is never passed
# on, because rex and voice-notify would otherwise use it as a default.
without_rex_context=(env -u REX_CLIENT -u REX_SESSION -u REX_BLOCK -u REX_SERVER)
uuid='[0-9a-fA-F]{8}(-[0-9a-fA-F]{4}){3}-[0-9a-fA-F]{12}'
rex_session='' rex_block='' rex_where='' rex_issue=''
rex_server=${REXURRECT_SERVER:-"unix://$HOME/Library/Application Support/rex/server.sock"}
rex_state=${REXURRECT_STATE_DIR:-"$HOME/Library/Application Support/rexurrect"}
rex_at() {
	local server=$1
	shift
	"${without_rex_context[@]}" rex -S "$server" --autostart=false --timeout 1s "$@"
}
# descends_from PID succeeds when this hook runs under PID. ps reports one
# parent per call; the step limit bounds a cyclic or corrupt answer.
descends_from() {
	local pid=$$ step
	for ((step = 0; step < 64; step++)); do
		((pid != $1)) || return 0
		((pid > 1)) || return 1
		pid=$(ps -o ppid= -p "$pid" 2>/dev/null) || return 1
		pid=${pid//[[:space:]]/}
		[[ $pid =~ ^[0-9]+$ ]] || return 1
	done
	return 1
}
# Claude and agy run hooks in their own process, so REX_BLOCK usually names
# their block. So does Codex when rexurrect-launch starts it, which sets RR_HOST
# and keeps it off the shared daemon. A daemon or tmux server started in another
# block inherits that block's REX_BLOCK, so accept it only when this hook runs
# under the block's terminal process.
resolve_own_rex() {
	local block=${REX_BLOCK:-} server=${REX_SERVER:-$rex_server} root session
	[[ $family != codex || ${RR_HOST:-} == codex ]] || return 0
	[[ $block =~ ^block:${uuid}$ ]] || return 0
	case "$server" in unix:///*) ;; *) return 0 ;; esac
	root=$(rex_at "$server" block call process -b "$block" -s "$block" 2>/dev/null |
		jq -er '.child.pid | numbers') || return 0
	[[ $root =~ ^[0-9]+$ ]] && ((root > 1)) && descends_from "$root" || return 0
	session=$(rex_at "$server" block inspect "$block" -s "$block" --json 2>/dev/null |
		jq -er --arg block "$block" --arg uuid "$uuid" 'select(.block.block_id == $block)
			| .session_id | strings | select(test("^session:" + $uuid + "$"))') || return 0
	rex_server=$server rex_session=$session rex_block=$block
}
resolve_rex() {
	local timer matches count target inspection
	[[ $conversation =~ ^${uuid}$ ]] || return 0
	case "$rex_server" in unix:///*) ;; *) return 0 ;; esac
	command -v rex >/dev/null 2>&1 && command -v rexurrect >/dev/null 2>&1 || return 0
	timer=$(command -v timeout || command -v gtimeout || true)
	[[ -n $timer ]] || return 0
	# The receipt-list command has a 30-second lock wait. Bound the whole call
	# within the existing ten-second notification hook deadline.
	if ! matches=$("${without_rex_context[@]}" "$timer" -k 1s 2s rexurrect receipt list \
		--server "$rex_server" --state-dir "$rex_state" --call-timeout 1s --json 2>/dev/null |
		jq -ce --arg host "$family" --arg conversation "$conversation" '
			if type != "array" then error("invalid receipt list") else
			[.[] | select(.host == $host and
				(.conversation | strings | ascii_downcase) == ($conversation | ascii_downcase))] end'); then
		return 0
	fi
	count=$(jq -r length <<<"$matches")
	((count > 0)) || return 0
	if ((count != 1)); then
		rex_issue="ambiguous Rex registration ($count receipts)"
		return 0
	fi
	if ! target=$(jq -er --arg uuid "$uuid" '.[0]
		| select(.command | strings | length > 0)
		| select(.session_id | strings | test("^session:" + $uuid + "$"))
		| select(.block_id | strings | test("^block:" + $uuid + "$"))
		| [.session_id, .block_id] | map(ascii_downcase) | @tsv' <<<"$matches"); then
		rex_issue='invalid Rex registration'
		return 0
	fi
	IFS=$'\t' read -r rex_session rex_block <<<"$target"
	if ! inspection=$(rex_at "$rex_server" block inspect "$rex_block" -s "$rex_session" --json 2>/dev/null) ||
		! jq -e --arg session "$rex_session" --arg block "$rex_block" \
			'.session_id == $session and .block.block_id == $block' <<<"$inspection" >/dev/null 2>&1; then
		rex_session='' rex_block=''
		rex_issue='stale Rex registration'
		return 0
	fi
}
resolve_own_rex
[[ -n $rex_session ]] || resolve_rex
# Name the block by its session and tab labels; Voice keeps the block ID for
# the click. Without either label, fall back to the session ID.
if [[ -n $rex_session ]]; then
	rex_where=$(rex_at "$rex_server" session inspect "$rex_session" --json 2>/dev/null |
		jq -er --arg session "$rex_session" --arg block "$rex_block" '
			def name: .label | strings | select(length > 0);
			select(.session_id == $session)
			| [name, (first(.windows[]? | select(any(.layers[]?.blocks[]?; .block_id == $block))) | name)]
			| select(length > 0) | join(" · ")') || rex_where=$rex_session
fi

tmux_running() { command -v tmux >/dev/null 2>&1 && tmux list-sessions >/dev/null 2>&1; }
pane=''
candidates=()
if [[ -n "$rex_session" || -n "$rex_issue" ]]; then
	: # A Rex receipt must not be replaced by a same-directory tmux guess.
elif [[ "$family" == claude || "$family" == agy ]]; then
	# Claude and agy run hooks inside their own process, so TMUX_PANE is their
	# pane, and an absent TMUX_PANE means it is not in tmux (for example Zed's
	# agent panel).
	if [[ -n "${TMUX_PANE:-}" ]] && tmux_running &&
		tmux display-message -p -t "$TMUX_PANE" '' >/dev/null 2>&1; then
		pane=$TMUX_PANE
	fi
elif [[ -n "$cwd" ]] && tmux_running; then
	# Codex's daemon environment names no pane, or the one it first started from.
	processes=$(ps -axww -o pid=,ppid=,comm=) || processes=''
	runs_codex() {
		awk -v root="$1" '
			{ parent[$1] = $2; name = $3; sub(/.*\//, "", name); command[$1] = name }
			END {
				for (pid in parent) {
					if (command[pid] != "codex") continue
					for (p = pid; p > 1 && (p in parent); p = parent[p]) if (p == root) exit 0
				}
				exit 1
			}' <<<"$processes"
	}
	while IFS=$'\t' read -r id pid path; do
		if [[ "$path" == "$cwd" ]] && runs_codex "$pid"; then
			candidates+=("$id")
		fi
	done < <(tmux list-panes -a -F $'#{pane_id}\t#{pane_pid}\t#{pane_current_path}')
	[[ ${#candidates[@]} -ne 1 ]] || pane=${candidates[0]}
fi

# Voice owns click handling. Give it only an exact pane and server; otherwise
# suppress the CLI's TMUX_PANE default, which may belong to a different session.
click=(--no-pane --no-rex)
if [[ -n "$rex_session" ]]; then
	subtitle="Rex $rex_where"
	group="agent-rex-${rex_block#block:}"
	click=(--no-pane --rex-session "$rex_session" --rex-block "$rex_block" --rex-server "$rex_server")
elif [[ -n "$rex_issue" ]]; then
	subtitle=$rex_issue
	group="agent-session-${session:-unknown}"
elif [[ -n "$pane" ]]; then
	# A pane can close between listing and lookup; still name it by id.
	where=$(tmux display-message -p -t "$pane" '#{session_name}:#{window_index}.#{pane_index}' \
		2>/dev/null) || where=''
	subtitle="tmux ${where:-pane} ($pane)"
	group="agent-pane-$pane"
	socket=$(tmux display-message -p '#{socket_path}' 2>/dev/null) || socket=''
	[[ -z "$socket" ]] || click=(--pane "$pane" --tmux-socket "$socket" --no-rex)
elif ((${#candidates[@]} > 1)); then
	listed=$(printf '%s, ' "${candidates[@]}")
	subtitle="one of ${#candidates[@]} $label panes in $project: ${listed%, }"
	group="agent-session-${session:-unknown}"
else
	subtitle='no Rex block or tmux pane'
	group="agent-session-${session:-unknown}"
fi

printf '%s' "$details" | "${without_rex_context[@]}" voice-notify --title "$label · $project" \
	--subtitle "$subtitle" --message "$message" --details-stdin --group "$group" "${click[@]}" \
	>/dev/null 2>&1 || exit 0
