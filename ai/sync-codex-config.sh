#!/bin/sh
# Rebuild each installed Codex config from the repository template plus the state
# Codex and its desktop app write. Everything else in an installed file, such as a
# legacy sandbox_mode or a notify command, is replaced by the template. Then merge
# our hooks into each hooks.json, where Rex keeps its own.
set -eu
script_dir=$(CDPATH='' cd -- "$(dirname "$0")" && pwd)
destination_root=${1:-$HOME}
template="$script_dir/codex/config.toml"
hooks_template="$script_dir/codex/hooks.json"
# Handlers this repository installs now or did before; every other one is kept.
managed_hooks='/\.(agents|codex)/hooks/'
# Profile-specific model choices and context limits; explicit template values win.
kept_keys='^(model|review_model|model_reasoning_effort|model_context_window|model_auto_compact_token_limit|service_tier)[[:space:]]*='
# Tables Codex writes; a header the template also defines is never kept.
kept_tables='^\[+(projects\.|plugins\.|marketplaces\.|mcp_servers\.|notice[].]|desktop[].]|hooks\.state\.")'
# Tables the template owns or retired, dropped even though Codex wrote them: MCP
# servers it renamed or forbids (with subtables), and hook trust for any profile's
# config.toml, which no longer holds hooks.
retired_tables='^\[+(mcp_servers\."?(computer-use|ida-pro)"?[].]|hooks\.state\."[^"]*/\.codex[^/"]*/config\.toml:)'
work=''
trap '[ -z "$work" ] || rm -rf "$work"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

for profile in codex codex-team codex-api; do
	directory="$destination_root/.$profile"
	[ -d "$directory" ] || continue
	installed="$directory/config.toml"
	work=$(mktemp -d "$directory/.config.XXXXXX")
	sed -e "s|\${HOME}|$HOME|g" -e "s|\${CODEX_HOME}|$directory|g" "$template" >"$work/template"
	# A host that opted in through ai/setup.sh runs Codex unrestricted: no sandbox
	# and no approvals. The command hook stays and applies its YOLO checks there.
	if [ -e "$destination_root/.agents/yolo" ]; then
		awk '
			/^default_permissions[[:space:]]*=/ { $0 = "default_permissions = \":danger-full-access\"" }
			/^approval_policy[[:space:]]*=/ { $0 = "approval_policy = \"never\"" }
			{ print }
		' "$work/template" >"$work/yolo"
		mv -f "$work/yolo" "$work/template"
	fi
	[ -f "$installed" ] || : >"$work/installed"
	[ ! -f "$installed" ] || cp "$installed" "$work/installed"
	{
		awk '/^\[/ { exit } { print }' "$work/template"
		KEPT_KEYS="$kept_keys" awk '
			function key(line) { sub(/[[:space:]]*=.*/, "", line); return line }
			NR == FNR {
				if ($0 ~ /^\[/) in_table = 1
				if (!in_table && $0 ~ ENVIRON["KEPT_KEYS"]) owned[key($0)] = 1
				next
			}
			/^\[/ { exit }
			$0 ~ ENVIRON["KEPT_KEYS"] && !(key($0) in owned) { print }
		' "$work/template" "$work/installed"
		printf '\n'
		awk 'found || /^\[/ { found = 1; print }' "$work/template"
		printf '\n# ── Kept from the installed file ─────────────────────────────────────────────\n'
		KEPT_TABLES="$kept_tables" RETIRED_TABLES="$retired_tables" awk '
			# First file: remember every template header and managed MCP server.
			NR == FNR {
				if ($0 ~ /^\[/) {
					header[$0] = 1
					if (match($0, /^\[+mcp_servers\.[^].]+/)) {
						server[substr($0, RSTART, RLENGTH)] = 1
					}
				}
				next
			}
			/^\[/ {
				keep = ($0 ~ ENVIRON["KEPT_TABLES"]) && !($0 in header)
				keep = keep && !($0 ~ ENVIRON["RETIRED_TABLES"])
				if (keep && match($0, /^\[+mcp_servers\.[^].]+/)) {
					keep = !(substr($0, RSTART, RLENGTH) in server)
				}
			}
			keep { print }
		' "$work/template" "$work/installed"
	} >"$work/config.toml"
	mkdir "$work/home"
	cp "$work/config.toml" "$work/home/config.toml"
	if command -v codex >/dev/null 2>&1 &&
		! CODEX_HOME="$work/home" codex features list >/dev/null 2>"$work/error"; then
		printf 'Codex rejected the rebuilt %s; it was left unchanged:\n' "$installed" >&2
		cat "$work/error" >&2
		exit 1
	fi
	[ ! -s "$directory/hooks.json" ] || cp "$directory/hooks.json" "$work/installed-hooks"
	[ -f "$work/installed-hooks" ] || echo '{}' >"$work/installed-hooks"
	if ! sed "s|\${HOME}|$HOME|g" "$hooks_template" |
		jq -e --arg managed "$managed_hooks" --slurpfile installed "$work/installed-hooks" '
			.hooks as $ours
			| $installed[0]
			| .hooks = ((.hooks // {})
				| map_values(map(.hooks |= map(select(.command // "" | test($managed) | not)))
					| map(select(.hooks | length > 0)))
				| reduce ($ours | to_entries[]) as $event (.;
					.[$event.key] = $event.value + (.[$event.key] // []))
				| with_entries(select(.value | length > 0)))
		' >"$work/hooks.json"; then
		printf 'Could not merge hooks into %s; the profile was left unchanged\n' "$directory/hooks.json" >&2
		exit 1
	fi
	chmod 600 "$work/config.toml" "$work/hooks.json"
	# Hooks go first, so that no moment leaves a profile without them.
	for file in hooks.json config.toml; do
		if [ -f "$directory/$file" ]; then
			! cmp -s "$work/$file" "$directory/$file" || continue
			cp -p "$directory/$file" "$directory/$file.bak"
		fi
		mv -f "$work/$file" "$directory/$file"
		printf 'Updated %s\n' "$directory/$file"
	done
	rm -rf "$work"
	work=''
done
