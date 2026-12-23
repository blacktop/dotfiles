#!/bin/sh
set -eu
# shellcheck source=ai/tests/lib.sh
. "$(dirname "$0")/lib.sh"
hook="$root/ai/hooks/notify-pane.sh"
bin="$scratch/bin"
notified="$scratch/notified"
details="$scratch/details"
multiline="$scratch/multiline"
max_details="$scratch/max-details"
oversized_details="$scratch/oversized-details"
project_first="$scratch/projects/first/dotfiles"
rex_server="unix://$scratch/rex.sock"
rex_state="$scratch/rexurrect state"
rex_session=session:11111111-1111-4111-8111-111111111111
rex_block=block:22222222-2222-4222-8222-222222222222
rex_other_session=session:33333333-3333-4333-8333-333333333333
rex_other_block=block:44444444-4444-4444-8444-444444444444
rex_conversation=55555555-5555-4555-8555-555555555555
# No real process ID is this large, so the hook can never be this process.
rex_root=999999
hook_session=s1
mkdir -p "$bin"
long=$(printf '%300s' '' | tr ' ' x)
printf '[note]\n  two   lines %s\n\n' "$long" >"$multiline"
# End with a multibyte character so a character count cannot pass for bytes.
{
	head -c 8388606 /dev/zero | tr '\000' x
	printf 'é'
} >"$max_details"
cp "$max_details" "$oversized_details"
printf x >>"$oversized_details"
ln -s "$(command -v jq)" "$bin/jq"
ln -s "$(command -v timeout || command -v gtimeout)" "$bin/timeout"
printf '[]\n' >"$scratch/receipts"
jq -nc --arg session "$rex_session" --arg block "$rex_block" \
	'{session_id:$session, block:{block_id:$block}}' >"$scratch/rex-inspection"
# The block sits in the second tab; the first holds another block.
rex_session_view() {
	jq -nc --arg session "$rex_session" --arg block "$rex_block" --arg other "$rex_other_block" \
		--arg label "$1" --arg tab "$2" '
		def named($name): if $name == "" then {} else {label:$name} end;
		{session_id:$session, windows:[
			{window_id:"window:1", label:"other-tab", layers:[{blocks:[{block_id:$other}]}]},
			({window_id:"window:2", layers:[{blocks:[{block_id:$block}]}]} + named($tab))]}
		+ named($label)' >"$scratch/rex-session"
}
rex_session_view rex-project agent-tab
cat >"$bin/rexurrect" <<SH
#!/bin/sh
[ "\${REX_CLIENT+x}\${REX_SESSION+x}\${REX_BLOCK+x}\${REX_SERVER+x}" = '' ] || exit 99
[ "\$1 \$2 \$3 \$4 \$5 \$6 \$7 \$8 \$9" = 'receipt list --server $rex_server --state-dir $rex_state --call-timeout 1s --json' ] || exit 99
[ ! -e "$scratch/receipt-failure" ] || exit 1
cat "$scratch/receipts"
SH
cat >"$bin/rex" <<SH
#!/bin/sh
[ "\${REX_CLIENT+x}\${REX_SESSION+x}\${REX_BLOCK+x}\${REX_SERVER+x}" = '' ] || exit 99
[ "\$1 \$2 \$3 \$4 \$5" = '-S $rex_server --autostart=false --timeout 1s' ] || exit 99
shift 5
case "\$*" in
'block inspect $rex_block -s $rex_session --json')
    [ ! -e "$scratch/stale-rex" ] || exit 1
    cat "$scratch/rex-inspection" ;;
'session inspect $rex_session --json')
    cat "$scratch/rex-session" ;;
'block call process -b $rex_block -s $rex_block')
    printf '%s\n' '{"child":{"pid":$rex_root,"name":"login"}}' ;;
'block inspect $rex_block -s $rex_block --json')
    cat "$scratch/rex-inspection" ;;
*) exit 1 ;;
esac
SH
# Fake tmux server: Claude in %53; Codex alone in Alpha (%44, beside a shell in
# %54) and twice in aarch64-rs (%51, %63).
printf '%s\t%s\t%s\n' %53 500 /work/Beta %44 530 /work/Alpha %54 540 /work/Alpha \
	%51 510 /work/aarch64-rs %63 520 /work/aarch64-rs %70 550 /work/Gone \
	%80 560 "$project_first" >"$scratch/panes"
cat >"$bin/tmux" <<SH
#!/bin/sh
[ ! -e "$scratch/no-server" ] || exit 1
case "\$1 \$2 \$3 \${4:-} \${5:-}" in
'list-sessions'*) exit 0 ;;
'list-panes -a'*) cat "$scratch/panes" ;;
"display-message -p #{socket_path}"*) [ ! -e "$scratch/no-socket" ] || exit 1; echo /private/tmp/tmux-501/default ;;
'display-message -p -t %53 ') ;;
'display-message -p -t %53 #{session_name}:'*) echo Beta:1.1 ;;
'display-message -p -t %44 #{session_name}:'*) echo Alpha:1.1 ;;
'display-message -p -t %80 #{session_name}:'*) echo dotfiles:1.1 ;;
*) exit 1 ;;
esac
SH
cat >"$scratch/processes" <<EOF
530 1 -fish
531 530 node
532 531 /opt/homebrew/lib/node_modules/@openai/codex/vendor/bin/codex
540 1 -fish
510 1 -fish
511 510 /opt/homebrew/bin/codex
520 1 -fish
521 520 /opt/homebrew/bin/codex
550 1 -fish
551 550 /opt/homebrew/bin/codex
560 1 -fish
561 560 /opt/homebrew/bin/codex
EOF
# Every process descends from the Rex block's terminal process unless the test
# marks REX_BLOCK as inherited from another block.
cat >"$bin/ps" <<SH
#!/bin/sh
case "\$*" in
'-axww -o pid=,ppid=,comm=') cat "$scratch/processes" ;;
'-o ppid= -p '*)
    if [ -e "$scratch/foreign-rex" ]; then echo '    1'; else echo '  $rex_root'; fi ;;
*) exit 1 ;;
esac
SH
cat >"$bin/voice-notify" <<SH
#!/bin/sh
[ "\${REX_CLIENT+x}\${REX_SESSION+x}\${REX_BLOCK+x}\${REX_SERVER+x}" = '' ] || exit 99
cat >"$details"
[ "\$(wc -c <"$details")" -le 8388608 ] || exit 64
printf '%s\n' "\$@" >"$notified"
[ ! -e "$scratch/voice-notify-fails" ] || exit 1
SH
chmod +x "$bin/tmux" "$bin/ps" "$bin/voice-notify" "$bin/rex" "$bin/rexurrect"

run_hook() {
	family=$1
	shift
	rm -f "$notified" "$details"
	env -u TMUX_PANE -u CLAUDE_CONFIG_DIR -u CODEX_HOME PATH="$bin:/usr/bin:/bin" \
		REXURRECT_SERVER="$rex_server" REXURRECT_STATE_DIR="$rex_state" "$@" "$shell" "$hook" "$family" ||
		fail "hook exited non-zero for $family"
	# The hook requests local notifications, gives Voice no shell command, and
	# never targets Zed.
	[ ! -e "$notified" ] ||
		! grep -Eq '^(-execute|--execute|--push|--notify-push|--zed-project)$' "$notified" ||
		fail 'unexpected delivery or click option'
	[ ! -e "$notified" ] || grep -qx -- --details-stdin "$notified" || fail 'missing Details input'
}
# speak FAMILY CWD TRANSCRIPT TEXT [env NAME=value ...] runs the hook once.
speak() {
	family=$1 cwd=$2 transcript=$3 text=$4
	shift 4
	jq -nc --arg session "$hook_session" --arg cwd "$cwd" --arg transcript "$transcript" --arg text "$text" \
		'{session_id: $session, cwd: $cwd, transcript_path: $transcript, tool_input: {text: $text}}' |
		run_hook "$family" "$@"
}
# Files avoid the operating system's argument-size limit for large messages.
speak_file() {
	family=$1 cwd=$2 transcript=$3 text_file=$4
	shift 4
	jq -nc --arg session "$hook_session" --arg cwd "$cwd" --arg transcript "$transcript" --rawfile text "$text_file" \
		'{session_id: $session, cwd: $cwd, transcript_path: $transcript, tool_input: {text: $text}}' |
		run_hook "$family" "$@"
}
# speak_agy SERVER TEXT sends agy's payload, where every MCP call is call_mcp_tool.
speak_agy() {
	jq -nc --arg server "$1" --arg text "$2" '{conversationId: "c1", workspacePaths: ["/work/Beta"],
		transcriptPath: "/h/.gemini/antigravity-cli/brain/c1/.system_generated/logs/transcript.jsonl",
		toolCall: {name: "call_mcp_tool",
			args: {ServerName: $server, ToolName: "say_tts", Arguments: {text: $text}}}}' |
		run_hook agy TMUX_PANE=%53
}
# arg FLAG prints the value the hook passed after FLAG.
arg() { awk -v flag="$1" 'take { print; exit } $0 == flag { take = 1 }' "$notified"; }
fail() {
	printf 'FAIL (%s): %s\n' "$shell" "$1" >&2
	exit 1
}

no_pane() {
	grep -qx -- --no-pane "$notified" || fail 'missing --no-pane'
	grep -qx -- --no-rex "$notified" || fail 'missing --no-rex'
	! grep -qx -- --pane "$notified" || fail 'unexpected pane target'
	! grep -qx -- --tmux-socket "$notified" || fail 'unexpected socket target'
}
pane_target() {
	grep -qx -- --no-rex "$notified" || fail 'missing --no-rex'
	[ "$(arg --pane)" = "$1" ] || fail 'wrong pane target'
	[ "$(arg --tmux-socket)" = /private/tmp/tmux-501/default ] || fail 'wrong socket target'
	! grep -qx -- --no-pane "$notified" || fail 'disabled resolved pane'
}
rex_target() {
	[ "$(arg --rex-session)" = "$rex_session" ] || fail 'wrong Rex session'
	[ "$(arg --rex-block)" = "$rex_block" ] || fail 'wrong Rex block'
	[ "$(arg --rex-server)" = "$rex_server" ] || fail 'wrong Rex server'
	grep -qx -- --no-pane "$notified" || fail 'missing Rex --no-pane'
	! grep -Eq '^--(pane|tmux-socket|no-rex|rex-client)$' "$notified" || fail 'mixed Rex target'
}
unique_receipt() {
	jq -nc --arg host "$1" --arg conversation "$rex_conversation" \
		--arg session "$rex_session" --arg block "$rex_block" \
		--arg other_session "$rex_other_session" --arg other_block "$rex_other_block" '
		[{host:$host, command:($host + "-team"), conversation:$conversation,
			session_id:$session, block_id:$block},
		{host:$host, command:($host + "-team"), conversation:"66666666-6666-4666-8666-666666666666",
			session_id:$other_session, block_id:$other_block}]' >"$scratch/receipts"
}
for shell in /bin/bash "$(command -v bash)"; do
	# An exact receipt wins over other agents in the same cwd and inherited
	# tmux/Rex daemon context. Details keeps all original bytes.
	hook_session=$rex_conversation
	unique_receipt codex
	speak_file codex "$project_first" /h/.codex-team/sessions/s1.jsonl "$multiline" \
		TMUX_PANE=%53 REX_SESSION="$rex_other_session" REX_BLOCK="$rex_other_block" \
		REX_SERVER=unix:///foreign/rex.sock REX_CLIENT=client:77777777-7777-4777-8777-777777777777
	rex_target
	[ "$(arg --subtitle)" = 'Rex rex-project · agent-tab' ] || fail 'Rex subtitle'
	[ "$(arg --group)" = "agent-rex-${rex_block#block:}" ] || fail 'Rex group'
	cmp -s "$multiline" "$details" || fail 'Rex Details changed'
	for text_file in "$max_details" "$oversized_details"; do
		speak_file codex "$project_first" /h/.codex-team/sessions/s1.jsonl "$text_file"
		rex_target
		if [ "$text_file" = "$max_details" ]; then
			cmp -s "$max_details" "$details" || fail 'maximum Rex Details changed'
		else
			printf '%s' "$(arg --message)" >"$scratch/short-details"
			cmp -s "$scratch/short-details" "$details" || fail 'oversized Rex Details not reduced'
		fi
	done
	unique_receipt claude
	speak claude "$project_first" /h/.claude-team/projects/p/s1.jsonl 'Claude in Rex' TMUX_PANE=%53
	rex_target

	# Multiple exact claims, invalid IDs, and stale membership suppress tmux
	# guessing even though this project has a unique eligible tmux pane.
	unique_receipt codex
	jq '.[1].conversation = .[0].conversation' "$scratch/receipts" >"$scratch/changed-receipts"
	mv "$scratch/changed-receipts" "$scratch/receipts"
	speak codex "$project_first" /h/.codex/sessions/s1.jsonl 'ambiguous Rex'
	[ "$(arg --subtitle)" = 'ambiguous Rex registration (2 receipts)' ] || fail 'Rex ambiguity lost'
	no_pane
	unique_receipt codex
	jq '.[0].block_id = "block:2222"' "$scratch/receipts" >"$scratch/changed-receipts"
	mv "$scratch/changed-receipts" "$scratch/receipts"
	speak codex "$project_first" /h/.codex/sessions/s1.jsonl 'invalid Rex'
	[ "$(arg --subtitle)" = 'invalid Rex registration' ] || fail 'short Rex ID accepted'
	no_pane
	unique_receipt codex
	jq 'del(.[0].command)' "$scratch/receipts" >"$scratch/changed-receipts"
	mv "$scratch/changed-receipts" "$scratch/receipts"
	speak codex "$project_first" /h/.codex/sessions/s1.jsonl 'inert Rex receipt'
	[ "$(arg --subtitle)" = 'invalid Rex registration' ] || fail 'inert Rex receipt accepted'
	no_pane
	unique_receipt codex
	touch "$scratch/stale-rex"
	speak codex "$project_first" /h/.codex/sessions/s1.jsonl 'stale Rex'
	[ "$(arg --subtitle)" = 'stale Rex registration' ] || fail 'stale Rex guessed'
	no_pane
	rm "$scratch/stale-rex"
	jq --arg block "$rex_other_block" '.block.block_id = $block' "$scratch/rex-inspection" >"$scratch/changed-inspection"
	mv "$scratch/changed-inspection" "$scratch/rex-inspection"
	speak codex "$project_first" /h/.codex/sessions/s1.jsonl 'wrong live block'
	[ "$(arg --subtitle)" = 'stale Rex registration' ] || fail 'mismatched live block accepted'
	no_pane
	jq --arg block "$rex_block" '.block.block_id = $block' "$scratch/rex-inspection" >"$scratch/changed-inspection"
	mv "$scratch/changed-inspection" "$scratch/rex-inspection"

	# Missing receipts, failed lookup, wrong host, and non-local endpoints retain
	# the existing tmux fallback, always suppressing automatic Rex detection.
	for fallback in missing unavailable host remote invalid_conversation; do
		unique_receipt codex
		hook_session=$rex_conversation
		case "$fallback" in
		missing) printf '[]\n' >"$scratch/receipts" ;;
		unavailable) touch "$scratch/receipt-failure" ;;
		host) unique_receipt claude ;;
		remote) ;;
		invalid_conversation) hook_session="$rex_conversation!" ;;
		esac
		if [ "$fallback" = remote ]; then
			speak codex "$project_first" /h/.codex/sessions/s1.jsonl 'fallback' REXURRECT_SERVER=ssh://other-host
		else
			speak codex "$project_first" /h/.codex/sessions/s1.jsonl 'fallback'
		fi
		pane_target %80
		rm -f "$scratch/receipt-failure"
	done
	printf '[]\n' >"$scratch/receipts"
	hook_session=s1

	# Claude names its own Rex block without a receipt, even when the receipt
	# lookup fails, and gets the same label and group as the receipt route.
	touch "$scratch/receipt-failure"
	speak claude "$project_first" /h/.claude/projects/p/s1.jsonl 'Claude in its block' \
		REX_BLOCK="$rex_block" REX_SERVER="$rex_server"
	rex_target
	[ "$(arg --subtitle)" = 'Rex rex-project · agent-tab' ] || fail 'own Rex subtitle'
	[ "$(arg --group)" = "agent-rex-${rex_block#block:}" ] || fail 'own Rex group'
	# Missing labels drop out of the subtitle; with none, the session ID names it.
	rex_session_view rex-project ''
	speak claude "$project_first" /h/.claude/projects/p/s1.jsonl 'unnamed tab' \
		REX_BLOCK="$rex_block" REX_SERVER="$rex_server"
	[ "$(arg --subtitle)" = 'Rex rex-project' ] || fail 'unnamed Rex tab'
	rex_session_view '' ''
	speak claude "$project_first" /h/.claude/projects/p/s1.jsonl 'unnamed session' \
		REX_BLOCK="$rex_block" REX_SERVER="$rex_server"
	[ "$(arg --subtitle)" = "Rex $rex_session" ] || fail 'unnamed Rex session'
	rex_session_view rex-project agent-tab
	rm "$scratch/receipt-failure"
	# A REX_BLOCK inherited from another block, as by a daemon or tmux server
	# started there, is not proof: Claude's own tmux pane is used instead.
	touch "$scratch/foreign-rex"
	speak claude /work/Beta /h/.claude/projects/p/s1.jsonl 'inherited block' \
		REX_BLOCK="$rex_block" REX_SERVER="$rex_server" TMUX_PANE=%53
	pane_target %53
	rm "$scratch/foreign-rex"
	# An inspection describing another block, or a remote server, is refused.
	cp "$scratch/rex-inspection" "$scratch/saved-inspection"
	jq --arg block "$rex_other_block" '.block.block_id = $block' "$scratch/saved-inspection" >"$scratch/rex-inspection"
	speak claude /work/Beta /h/.claude/projects/p/s1.jsonl 'other block' \
		REX_BLOCK="$rex_block" REX_SERVER="$rex_server"
	no_pane
	mv "$scratch/saved-inspection" "$scratch/rex-inspection"
	speak claude /work/Beta /h/.claude/projects/p/s1.jsonl 'remote server' \
		REX_BLOCK="$rex_block" REX_SERVER=ssh://other-host
	no_pane
	# Codex's shared daemon environment never names the agent's block.
	speak codex /work/Alpha /h/.codex/sessions/s1.jsonl 'daemon block' \
		REX_BLOCK="$rex_block" REX_SERVER="$rex_server"
	pane_target %44
	# A Codex that rexurrect-launch started names its block, with no receipt.
	speak codex /work/Alpha /h/.codex/sessions/s1.jsonl 'launched Codex' \
		RR_HOST=codex REX_BLOCK="$rex_block" REX_SERVER="$rex_server"
	rex_target
	touch "$scratch/foreign-rex"
	speak codex /work/Alpha /h/.codex/sessions/s1.jsonl 'inherited marker' \
		RR_HOST=codex REX_BLOCK="$rex_block" REX_SERVER="$rex_server"
	pane_target %44
	rm "$scratch/foreign-rex"

	# Claude names its own pane; Voice resolves the terminal app at click time.
	speak claude /work/Beta /h/.claude-ddb/projects/p/s1.jsonl 'Beta says: tests pass.' TMUX_PANE=%53
	[ "$(arg --title)" = 'Claude DDB · Beta' ] || fail 'claude title'
	[ "$(arg --subtitle)" = 'tmux Beta:1.1 (%53)' ] || fail 'claude subtitle'
	[ "$(arg --message)" = 'Beta says: tests pass.' ] || fail 'claude message'
	[ "$(arg --group)" = 'agent-pane-%53' ] || fail 'claude group'
	pane_target %53

	# agy names its own pane like Claude; only mcp-tts calls are spoken text.
	speak_agy mcp-tts 'Beta says: agy done.'
	[ "$(arg --title)" = 'Antigravity · Beta' ] || fail 'agy title'
	[ "$(arg --message)" = 'Beta says: agy done.' ] || fail 'agy message'
	pane_target %53
	speak_agy exa 'search results'
	[ ! -e "$notified" ] || fail 'agy notified for another MCP server'

	# Claude outside tmux is never matched to another pane in the same directory.
	speak claude /work/Beta /h/.claude/projects/p/s1.jsonl 'hi'
	[ "$(arg --subtitle)" = 'no Rex block or tmux pane' ] || fail 'claude outside tmux'
	[ "$(arg --title)" = 'Claude · Beta' ] || fail 'default claude title'
	no_pane

	# Codex is found by directory; a TMUX_PANE inherited by its daemon is ignored.
	speak codex /work/Alpha /h/.codex-team/sessions/2026/s1.jsonl 'Alpha says: done.' TMUX_PANE=%53
	[ "$(arg --title)" = 'Codex Team · Alpha' ] || fail 'codex title'
	[ "$(arg --subtitle)" = 'tmux Alpha:1.1 (%44)' ] || fail 'codex subtitle'
	pane_target %44

	# Two Codex panes in one directory are listed, and a click does not guess.
	speak codex /work/aarch64-rs /h/.codex/sessions/2026/s1.jsonl 'building' TMUX_PANE=%53
	[ "$(arg --subtitle)" = 'one of 2 Codex panes in aarch64-rs: %51, %63' ] || fail 'ambiguous'
	[ "$(arg --group)" = 'agent-session-s1' ] || fail 'ambiguous group'
	no_pane

	# A pane that closes before it is described is still named by its id.
	speak codex /work/Gone /h/.codex/sessions/s1.jsonl 'bye'
	[ "$(arg --subtitle)" = 'tmux pane (%70)' ] || fail 'vanished pane'
	pane_target %70

	# Only the banner is normalized and cut; Details preserves every byte,
	# including the final newlines.
	speak_file codex /work/Alpha /h/.codex/sessions/s1.jsonl "$multiline"
	message=$(arg --message)
	case "$message" in '[note] two lines x'*'…') ;; *) fail "message: $message" ;; esac
	[ "${#message}" -le 242 ] || fail 'message length'
	cmp -s "$multiline" "$details" || fail 'multiline Details changed'

	# Exactly 8 MiB fits. One byte over keeps the banner and short Details.
	speak_file codex /work/Alpha /h/.codex/sessions/s1.jsonl "$max_details"
	cmp -s "$max_details" "$details" || fail 'maximum Details changed'
	speak_file codex /work/Alpha /h/.codex/sessions/s1.jsonl "$oversized_details"
	message=$(arg --message)
	case "$message" in x*'…') ;; *) fail 'oversized banner lost' ;; esac
	[ "${#message}" -le 242 ] || fail 'oversized banner length'
	printf '%s' "$message" >"$scratch/short-details"
	cmp -s "$scratch/short-details" "$details" || fail 'oversized Details not reduced'

	# No tmux server: still notify, with no click action.
	touch "$scratch/no-server"
	speak codex /work/Alpha /h/.codex/sessions/s1.jsonl 'hello'
	[ "$(arg --subtitle)" = 'no Rex block or tmux pane' ] || fail 'no server subtitle'
	no_pane
	rm "$scratch/no-server"

	# A missing server identity never lets Voice use an inherited pane/socket.
	touch "$scratch/no-socket"
	speak codex /work/Alpha /h/.codex/sessions/s1.jsonl 'hello' TMUX_PANE=%53
	no_pane
	rm "$scratch/no-socket"

	# A failed notification cannot fail the agent's tool call.
	touch "$scratch/voice-notify-fails"
	speak codex /work/Alpha /h/.codex/sessions/s1.jsonl 'delivery failure'
	rm "$scratch/voice-notify-fails"

	# Nothing spoken, or no notifier installed: post nothing, succeed.
	speak codex /work/Alpha /h/.codex/sessions/s1.jsonl ''
	[ ! -e "$notified" ] || fail 'empty text notified'
	jq -nc '{cwd: "/work/Alpha", tool_input: {text: "x"}}' |
		env -u CLAUDE_CONFIG_DIR -u CODEX_HOME PATH="$scratch/none:/usr/bin:/bin" "$shell" "$hook" codex || fail 'missing notifier'

	# An explicit message replaces the spoken text (attention events use this).
	override='Needs approval

'
	jq -nc '{cwd: "/work/Beta", tool_input: {text: "ignored"}}' |
		env -u CLAUDE_CONFIG_DIR -u CODEX_HOME PATH="$bin:/usr/bin:/bin" TMUX_PANE=%53 "$shell" "$hook" claude "$override"
	[ "$(arg --message)" = 'Needs approval' ] || fail 'explicit message'
	printf '%s' "$override" >"$scratch/explicit-details"
	cmp -s "$scratch/explicit-details" "$details" || fail 'explicit Details changed'

	# An unknown agent family is a usage error.
	if echo '{}' | env -u CLAUDE_CONFIG_DIR -u CODEX_HOME PATH="$bin:/usr/bin:/bin" "$shell" "$hook" gemini 2>/dev/null; then
		fail 'unknown family accepted'
	fi
done
echo 'notify-pane: PASS'
