#!/bin/sh
set -eu
# shellcheck source=ai/tests/lib.sh
. "$(dirname "$0")/lib.sh"
hook="$root/ai/hooks/notify-attention.sh"
secret='SECRET rm -rf /tmp'
spoken_log="$scratch/spoken"
notified="$scratch/notified"
mkdir -p "$scratch/bin" "$scratch/home/.agents"

# Stand in for the voices, the player and the notifier so the test is silent and
# can see what was asked: say renders the phrase into the clip, and afplay logs
# the volume and the clip's text. voice-say is present so the test shows alerts
# never use it.
ln -s "$(command -v jq)" "$scratch/bin/jq"
cat >"$scratch/bin/say" <<SH
#!/bin/sh
[ ! -e "$scratch/say-slow" ] || sleep 3
[ "\$1 \$2" = '--file-format=AIFF -o' ] && printf '%s' "\$4" >"\$3"
SH
cat >"$scratch/bin/afplay" <<SH
#!/bin/sh
echo "play \$2|\$(cat "\$3")" >>"$spoken_log"
SH
printf '#!/bin/sh\necho "voice-say|$*" >>"%s"\n' "$spoken_log" >"$scratch/bin/voice-say"
printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s"\n' "$notified" >"$scratch/bin/voice-notify"
chmod +x "$scratch/bin/say" "$scratch/bin/afplay" "$scratch/bin/voice-say" \
	"$scratch/bin/voice-notify"

# notify SESSION EVENT TYPE [NAME=value ...] prints "title|message" of the
# notification it posted, if any. The hook itself prints nothing.
notify() {
	session=$1 event=$2 kind=$3
	shift 3
	rm -f "$notified"
	printed=$(jq -nc --arg session "$session" --arg event "$event" --arg kind "$kind" \
		--arg secret "$secret" --arg text "${error_text:-}" \
		'{session_id: $session, hook_event_name: $event, message: $secret, error_details: $secret,
			last_assistant_message: $text, cwd: "/work/proj"}
			+ if $event == "StopFailure" then {error: $kind} else {notification_type: $kind} end' |
		env -u TMUX_PANE -u CLAUDE_CONFIG_DIR -u CODEX_HOME TMPDIR="$scratch" HOME="$scratch/home" PATH="$scratch/bin:/usr/bin:/bin" \
			"$@" bash "$hook")
	[ -z "$printed" ]
	[ ! -e "$notified" ] || printf '%s|%s\n' "$(arg --title)" "$(arg --message)"
}
arg() { awk -v flag="$1" 'take { print; exit } $0 == flag { take = 1 }' "$notified"; }
# Speech is detached from the hook, so wait for it to land.
spoken() {
	tries=0
	while [ ! -s "$spoken_log" ] && [ "$tries" -lt 50 ]; do
		sleep 0.1
		tries=$((tries + 1))
	done
	cat "$spoken_log" 2>/dev/null || true
	rm -f "$spoken_log"
}
banner() { printf '%s · proj|%s' "$1" "$2"; }

# Approval: banner plus a spoken phrase.
[ "$(notify s1 Notification permission_prompt)" = "$(banner Claude 'Needs approval')" ]
[ "$(spoken)" = 'play 0.5|Claude needs approval' ]
[ "$(notify s1 Notification elicitation_dialog)" = "$(banner Claude 'An MCP server needs input')" ]
[ "$(spoken)" = 'play 0.5|Claude has an MCP server waiting for input' ]
[ "$(notify s1 Notification agent_needs_input)" = "$(banner Claude 'A background agent needs input')" ]
[ "$(spoken)" = 'play 0.5|Claude has a background agent waiting for input' ]

# A failure picks its phrase from the error type, never the error text.
[ "$(notify f1 StopFailure rate_limit)" = "$(banner Claude 'Turn stopped: the API is busy')" ]
[ "$(spoken)" = 'play 0.5|Claude stopped because the API is busy' ]
[ "$(notify f2 StopFailure billing_error)" = "$(banner Claude 'Turn stopped: sign-in or billing problem')" ]
[ "$(spoken)" = 'play 0.5|Claude stopped on a sign-in or billing problem' ]
# A spent usage allowance arrives as rate_limit too; only its text differs. The
# text picks the phrase and still reaches neither the banner nor the voice.
error_text="You've hit your weekly limit · resets Sep 25 at 7am (America/Denver)"
[ "$(notify f4 StopFailure rate_limit)" = "$(banner Claude 'Turn stopped: usage limit reached')" ]
[ "$(spoken)" = 'play 0.5|Claude stopped because the usage limit is reached' ]
error_text=''
[ "$(notify f3 StopFailure unknown)" = "$(banner Claude 'Turn ended with an API error')" ]
[ "$(spoken)" = 'play 0.5|Claude stopped on an API error' ]

# The profile names the alert; payload text reaches neither banner nor voice.
[ "$(notify s2 Notification permission_prompt CLAUDE_CONFIG_DIR=/home/u/.claude-team)" = \
	"$(banner 'Claude Team' 'Needs approval')" ]
[ "$(spoken)" = 'play 0.5|Claude Team needs approval' ]
[ -z "$(notify s3 Notification permission_prompt | grep SECRET || true)" ]
! grep -q SECRET "$notified" || exit 1
[ -z "$(spoken | grep SECRET || true)" ]

# Slow speech never holds up the banner.
: >"$scratch/say-slow"
started=$(date +%s)
[ -n "$(notify v3 Notification permission_prompt)" ]
[ $(($(date +%s) - started)) -lt 2 ]
rm "$scratch/say-slow"
[ "$(spoken)" = 'play 0.5|Claude needs approval' ]

# The mute file silences speech and keeps the banner.
: >"$scratch/home/.agents/notify-mute"
[ "$(notify m1 Notification permission_prompt)" = "$(banner Claude 'Needs approval')" ]
sleep 0.5
[ ! -e "$spoken_log" ]
rm "$scratch/home/.agents/notify-mute"
# Every clip spoken so far was removed after playing.
[ -z "$(find "$scratch" -name 'speak-alert.*')" ]

# A repeat within the cooldown is silent; another session or an expired stamp is not.
[ -z "$(notify s1 Notification permission_prompt)" ]
# The two dialog types share one slot, and so do all failures.
[ -z "$(notify s1 Notification elicitation_url_dialog)" ]
[ -z "$(notify f1 StopFailure billing_error)" ]
sleep 0.5
[ ! -e "$spoken_log" ]
[ -n "$(notify s4 Notification permission_prompt)" ]
echo 1 >"$scratch/agents-notify-$(id -u)/s1.approval"
[ -n "$(notify s1 Notification permission_prompt)" ]
spoken >/dev/null

# Events nobody needs to act on stay silent.
[ -z "$(notify s5 Notification idle_prompt)" ]
[ -z "$(notify s5 Notification auth_success)" ]
[ -z "$(notify s5 Stop '')" ]

# A hostile session id cannot leave the state directory; bad input exits cleanly.
notify '../../escape' Notification permission_prompt >/dev/null
[ -z "$(find "$scratch" -name 'escape*' -not -path "*/agents-notify-*/*")" ]
printf 'not json' | env TMPDIR="$scratch" PATH="$scratch/bin:/usr/bin:/bin" bash "$hook" >/dev/null 2>&1
printf '{}' | env TMPDIR="$scratch" PATH="$scratch/bin:/usr/bin:/bin" bash "$hook"

printf 'PASS: notifications, phrase per alert in the system voice at half volume, detached speech, mute, cooldown, ignored events and bad input\n'
