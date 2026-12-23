#!/bin/sh
set -eu
# shellcheck source=ai/tests/lib.sh
. "$(dirname "$0")/lib.sh"
tracked="$root/rex/init.lua"

mkdir "$scratch/bin"
cat >"$scratch/bin/rex" <<'SH'
#!/bin/sh
[ "$1 $2 $3" = "config check $HOME/.config/rex/init.lua" ] || exit 99
echo checked >"$HOME/checked"
[ ! -e "$HOME/reject" ] || { echo 'init.lua:3: syntax error'; exit 1; }
SH
chmod +x "$scratch/bin/rex"

fail() {
	printf 'FAIL: %s: %s\n' "$name" "$1" >&2
	exit 1
}
# Each case gets a HOME of its own.
case_home() {
	name=$1
	home="$scratch/$name"
	config="$home/.config/rex/init.lua"
	mkdir -p "$home/.config/rex"
}
setup() {
	env HOME="$home" PATH="$scratch/bin:/usr/bin:/bin" \
		sh "$root/rex/setup.sh" >"$home/output" 2>&1
}
expect_link() {
	setup || fail 'setup failed'
	[ "$(readlink "$config")" = "$tracked" ] || fail 'not linked to the tracked file'
	[ -e "$home/checked" ] || fail 'the configuration was not checked'
}

case_home no-folder
rmdir "$home/.config/rex"
expect_link
expect_link # A second run changes nothing.

case_home same-file
cp "$tracked" "$config"
expect_link

case_home other-link
echo '-- elsewhere' >"$home/elsewhere.lua"
ln -s "$home/elsewhere.lua" "$config"
expect_link
[ "$(cat "$home/elsewhere.lua")" = '-- elsewhere' ] || fail 'wrote through the old link'

case_home dangling-link
ln -s "$home/missing.lua" "$config"
expect_link

case_home different-file
echo '-- my own rules' >"$config"
setup || fail 'setup failed'
[ ! -L "$config" ] || fail 'replaced by a link'
[ "$(cat "$config")" = '-- my own rules' ] || fail 'contents changed'
grep -qF "Kept existing $config" "$home/output" || fail 'kept without saying so'

case_home rejected
touch "$home/reject"
if setup; then fail 'setup passed'; fi
grep -qF 'init.lua:3: syntax error' "$home/output" || fail 'the reason was not shown'

echo 'rex-setup: PASS'
