#!/bin/sh
set -eu
# shellcheck source=ai/tests/lib.sh
. "$(dirname "$0")/lib.sh"
helper="$root/ai/hooks/speak-alert.sh"
lock="$scratch/home/Library/Caches/mcp-tts/speech.lock"
played="$scratch/played"
mkdir -p "$scratch/bin" "$scratch/home"

# say renders the phrase into the clip and notes the clip's path. afplay logs
# the volume, the clip's text, and whether the speech lock was held while it
# played.
cat >"$scratch/bin/say" <<SH
#!/bin/sh
echo "\$3" >"$scratch/clip"
[ "\$1 \$2" = '--file-format=AIFF -o' ] && printf '%s' "\$4" >"\$3"
SH
cat >"$scratch/bin/afplay" <<SH
#!/bin/sh
state=\$(/usr/bin/perl -MFcntl=:flock -e 'open(my \$f, "<", shift) or die;
	print flock(\$f, LOCK_EX | LOCK_NB) ? "free" : "held"' "$lock")
echo "play \$2|\$(cat "\$3")|lock \$state" >>"$played"
SH
chmod +x "$scratch/bin/say" "$scratch/bin/afplay"

# speak PHRASE runs the helper as launchd would, without TMPDIR. A set
# wait_seconds becomes SPEAK_ALERT_WAIT_SECONDS.
speak() {
	env -u TMPDIR HOME="$scratch/home" PATH="$scratch/bin:/usr/bin:/bin" \
		${wait_seconds:+"SPEAK_ALERT_WAIT_SECONDS=$wait_seconds"} bash "$helper" "$@" \
		2>"$scratch/stderr"
}
wait_seconds=''
# hold SECONDS takes mcp-tts's speech lock in the background, as another
# speaker would, and returns once it is held.
hold() {
	rm -f "$scratch/holding"
	/usr/bin/perl -MFcntl=:flock -e 'open(my $f, ">>", $ARGV[0]) or die; flock($f, LOCK_EX) or die;
		open(my $m, ">", $ARGV[1]) or die; close $m; sleep $ARGV[2]' \
		"$lock" "$scratch/holding" "$1" &
	holder=$!
	while [ ! -e "$scratch/holding" ]; do sleep 0.05; done
}
clip_removed() { [ ! -e "$(cat "$scratch/clip")" ]; }

# The phrase plays at mcp-tts's volume while the lock is held, and the clip is
# removed. The lock lives where mcp-tts keeps it, in a private folder.
speak 'Claude needs approval'
[ "$(cat "$played")" = 'play 0.5|Claude needs approval|lock held' ]
clip_removed
[ "$(stat -f %Lp "$scratch/home/Library/Caches/mcp-tts")" = 700 ]
rm "$played"

# Another speaker holding the lock delays the phrase until it lets go.
hold 2
started=$(date +%s)
speak 'Antigravity needs approval'
[ $(($(date +%s) - started)) -ge 1 ]
[ "$(cat "$played")" = 'play 0.5|Antigravity needs approval|lock held' ]
wait "$holder"
rm "$played"

# When the lock stays held past the wait, nothing plays and the error says so.
hold 3
wait_seconds=1
if speak 'Claude needs approval'; then exit 1; fi
grep -q 'held .* for 1s; nothing was spoken' "$scratch/stderr"
[ ! -e "$played" ]
clip_removed
wait "$holder"

# A wait that is not a whole number of seconds is refused before speaking.
wait_seconds=soon
if speak 'Claude needs approval'; then exit 1; fi
grep -q "must be a whole number of seconds above 0, not 'soon'" "$scratch/stderr"
[ ! -e "$played" ]

echo 'PASS speak-alert plays in turn with mcp-tts at its volume and gives up after the wait'
