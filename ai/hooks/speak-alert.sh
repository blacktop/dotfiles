#!/bin/bash
set -euo pipefail

# Speak a fixed alert phrase in the system voice, taking turns with mcp-tts so
# an alert never talks over a spoken summary or another alert.
#
#   speak-alert.sh PHRASE
#
# mcp-tts serializes all speech through an flock on its speech lock and plays
# clips with afplay at its default volume of 0.5. This does the same: the phrase
# is rendered first, then played while holding that lock. mcp-tts gives up on
# its turn after 45 seconds and speaks nothing; so does this.
# SPEAK_ALERT_WAIT_SECONDS changes that wait.
phrase=${1:?usage: speak-alert.sh PHRASE}
volume=0.5
wait_seconds=${SPEAK_ALERT_WAIT_SECONDS:-45}
if [[ ! $wait_seconds =~ ^[1-9][0-9]*$ ]]; then
	echo "speak-alert.sh: SPEAK_ALERT_WAIT_SECONDS must be a whole number of seconds above 0," \
		"not '$wait_seconds'" >&2
	exit 2
fi
lock_dir="$HOME/Library/Caches/mcp-tts"
# launchd sets no TMPDIR; this is the per-user folder it would name.
clip_dir=${TMPDIR:-$(getconf DARWIN_USER_TEMP_DIR)}

clip=$(mktemp "${clip_dir%/}/speak-alert.XXXXXX")
trap 'rm -f "$clip"' EXIT
say --file-format=AIFF -o "$clip" "$phrase"
mkdir -p "${lock_dir%/*}"
mkdir -m 700 "$lock_dir" 2>/dev/null || [[ -d $lock_dir ]]
# The player inherits the locked descriptor, so the lock is held until the
# sound ends and released by the kernel even if the player is killed.
/usr/bin/perl -MFcntl=:flock,O_RDWR,O_CREAT,O_NOFOLLOW -e '
	my ($path, $wait, @player) = @ARGV;
	$^F = 255;
	sysopen(my $lock, $path, O_RDWR | O_CREAT | O_NOFOLLOW, 0600)
		or die "speak-alert.sh: opening $path: $!\n";
	local $SIG{ALRM} = sub {
		die "speak-alert.sh: other speech held $path for ${wait}s; nothing was spoken\n";
	};
	alarm $wait;
	flock($lock, LOCK_EX) or die "speak-alert.sh: locking $path: $!\n";
	alarm 0;
	exec { $player[0] } @player or die "speak-alert.sh: running $player[0]: $!\n";
' "$lock_dir/speech.lock" "$wait_seconds" afplay -v "$volume" "$clip"
