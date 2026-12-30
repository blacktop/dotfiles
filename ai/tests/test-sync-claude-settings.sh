#!/bin/sh
set -eu
# shellcheck source=ai/tests/lib.sh
. "$(dirname "$0")/lib.sh"
mkdir -p "$scratch/ai/claude" "$scratch/bin" "$scratch/profiles/.claude" "$scratch/profiles/.claude-team"
cp "$root/ai/sync-claude-settings.sh" "$scratch/ai/"
cat >"$scratch/bin/uname" <<'SH'
#!/bin/sh
cat "$(dirname "$0")/platform"
SH
cat >"$scratch/bin/getconf" <<'SH'
#!/bin/sh
[ "$1" = DARWIN_USER_TEMP_DIR ] || exit 1
cat "$(dirname "$0")/native-temp"
SH
chmod +x "$scratch/bin/uname" "$scratch/bin/getconf"
printf 'Linux\n' >"$scratch/bin/platform"
sync() { PATH="$scratch/bin:$PATH" sh "$scratch/ai/sync-claude-settings.sh" "$scratch/profiles"; }
value() { jq -c "$2" "$scratch/profiles/$1/settings.json"; }

cat >"$scratch/ai/claude/settings.json" <<'JSON'
{
  "permissions": { "deny": ["Bash(sudo *)", "Read(~/.ssh/**)"] },
  "autoMode": { "allow": ["repo allow"], "soft_deny": ["repo soft deny"] },
  "sandbox": { "enabled": true, "network": {
    "allowUnixSockets": ["~/Library/Application Support/rex/server.sock", "/var/run/docker.sock"]
  } },
  "hooks": {
    "PreToolUse": [{ "matcher": "Bash", "hooks": [
      { "type": "command", "command": "inline-guard" },
      { "type": "command", "command": "echo 'BLOCKED: Use trash instead of rm'; exit 2" },
      { "type": "command", "command": "bash \"$HOME/.agents/hooks/block-git-push.sh\"" }
    ] }],
    "Notification": [{ "matcher": "permission_prompt", "hooks": [
      { "type": "command", "command": "bash \"$HOME/.agents/hooks/notify-attention.sh\"", "timeout": 5 }
    ] }]
  },
  "enabledPlugins": { "shared@market": true }
}
JSON
cat >"$scratch/profiles/.claude-team/settings.json" <<'JSON'
{
  "model": "profile-model",
  "effortLevel": "high",
  "alwaysThinkingEnabled": true,
  "includeCoAuthoredBy": false,
  "skipDangerousModePermissionPrompt": true,
  "skipAutoPermissionPrompt": true,
  "autoUpdatesChannel": "stable",
  "permissions": { "deny": ["Bash(local only)"], "allow": ["Bash(ls *)"] },
  "autoMode": { "allow": ["profile allow"], "environment": ["profile note"] },
  "sandbox": { "enabled": false, "filesystem": { "allowRead": ["~/.ssh"] } },
  "hooks": {
    "SessionStart": [{ "matcher": "", "hooks": [
      { "type": "command", "command": "local-session" },
      { "type": "command", "command": "bash '/h/.tmux/plugins/tmux-assistant-resurrect/hooks/claude-session-track.sh'" }
    ] }],
    "SessionEnd": [{ "hooks": [
      { "type": "command", "command": "bash '/h/.tmux/plugins/tmux-assistant-resurrect/hooks/claude-session-cleanup.sh'" }
    ] }],
    "PreToolUse": [
      { "matcher": "Bash", "hooks": [
        { "type": "command", "command": "inline-guard", "timeout": 9 },
        { "type": "command", "command": "echo 'BLOCKED: Use feature branches, not direct push to main'" },
        { "type": "command", "command": "bash \"$HOME/.agents/hooks/block-git-push.sh\" --old-flag" },
        { "type": "command", "command": "local-bash-guard" }
      ] },
      { "matcher": "AskUserQuestion|ExitPlanMode", "hooks": [
        { "type": "command", "command": "python3 \"$HOME/.agents/hooks/tts-notify.py\" claude-hook", "async": true }
      ] }
    ],
    "Notification": [
      { "matcher": "permission_prompt|elicitation_dialog", "hooks": [
        { "type": "command", "command": "python3 \"$HOME/.agents/hooks/tts-notify.py\" claude-hook", "async": true },
        { "type": "command", "command": "local-notifier" }
      ] }
    ],
    "StopFailure": [{ "hooks": [
      { "type": "command", "command": "python3 \"$HOME/.agents/hooks/tts-notify.py\" claude-hook", "async": true }
    ] }]
  },
  "enabledPlugins": { "local@market": true }
}
JSON

sync >/dev/null
# A profile without settings receives the repository copy; absent profiles are skipped.
jq --arg home "$HOME" '.sandbox.network.allowUnixSockets[0] = ($home + "/Library/Application Support/rex/server.sock")' \
	"$scratch/ai/claude/settings.json" | cmp - "$scratch/profiles/.claude/settings.json"
[ ! -e "$scratch/profiles/.claude-ddb" ]

# Repository keys win, profile-only keys survive, retired keys are dropped.
[ "$(value .claude-team '.permissions.deny')" = '["Bash(sudo *)","Read(~/.ssh/**)"]' ]
[ "$(value .claude-team '.sandbox.enabled')" = true ]
[ "$(value .claude-team '.sandbox.network.allowUnixSockets')" = \
	"$(jq -cn --arg home "$HOME" '[$home + "/Library/Application Support/rex/server.sock", "/var/run/docker.sock"]')" ]
[ "$(value .claude-team '.model')" = '"profile-model"' ]
[ "$(value .claude-team '.effortLevel')" = '"high"' ]
# permissions and sandbox are replaced whole: a profile-only allow rule or
# readable path would otherwise survive every sync.
[ "$(value .claude-team '.permissions | has("allow")')" = false ]
[ "$(value .claude-team '.sandbox | has("filesystem")')" = false ]
# autoMode is replaced whole too, except the environment notes Claude Code writes
# into the profile.
[ "$(value .claude-team '.autoMode')" = \
	'{"allow":["repo allow"],"soft_deny":["repo soft deny"],"environment":["profile note"]}' ]
[ "$(value .claude-team 'has("skipDangerousModePermissionPrompt") or has("skipAutoPermissionPrompt")')" = false ]
[ "$(value .claude-team '.enabledPlugins | keys')" = '["local@market","shared@market"]' ]
[ "$(value .claude-team 'has("alwaysThinkingEnabled") or has("includeCoAuthoredBy")')" = false ]
[ "$(value .claude-team 'has("autoUpdatesChannel")')" = false ]
[ "$(jq -r '.sandbox.enabled' "$scratch/profiles/.claude-team/settings.json.bak")" = false ]

# Hooks merge per event. Repository groups come first and appear once; retired
# tts-notify and tmux-assistant-resurrect handlers and stale copies of managed
# ones go; local handlers stay, and an event left with nothing is dropped.
[ "$(value .claude-team '.hooks | keys')" = '["Notification","PreToolUse","SessionStart"]' ]
[ "$(value .claude-team '[.hooks.SessionStart[].hooks[].command]')" = '["local-session"]' ]
[ "$(value .claude-team '.hooks.PreToolUse[0]')" = "$(jq -c '.hooks.PreToolUse[0]' "$scratch/ai/claude/settings.json")" ]
[ "$(value .claude-team '.hooks.PreToolUse[1:]')" = '[{"matcher":"Bash","hooks":[{"type":"command","command":"local-bash-guard"}]}]' ]
[ "$(value .claude-team '.hooks.Notification[0]')" = "$(jq -c '.hooks.Notification[0]' "$scratch/ai/claude/settings.json")" ]
[ "$(value .claude-team '.hooks.Notification[1] | [.matcher, (.hooks[] | .command)]')" = '["permission_prompt|elicitation_dialog","local-notifier"]' ]
[ "$(value .claude-team '.hooks.SessionStart[0].hooks[0].command')" = '"local-session"' ]
[ "$(grep -c 'tts-notify' "$scratch/profiles/.claude-team/settings.json" || true)" = 0 ]

# A repeat run changes nothing and reports nothing.
before=$(cksum <"$scratch/profiles/.claude-team/settings.json")
[ -z "$(sync)" ]
[ "$before" = "$(cksum <"$scratch/profiles/.claude-team/settings.json")" ]

# Darwin installs discover and canonicalize the host temp path for both new and
# existing profiles. Changing it replaces the old grant on the next sync.
mkdir -p "$scratch/native-a" "$scratch/native-b" "$scratch/profiles/.claude-ddb"
ln -s "$scratch/native-a" "$scratch/native-link"
printf 'Darwin\n' >"$scratch/bin/platform"
printf '%s/\n' "$scratch/native-link" >"$scratch/bin/native-temp"
sync >/dev/null
for profile in .claude .claude-team .claude-ddb; do
	[ "$(value "$profile" '.sandbox.filesystem.allowWrite | .[]')" = "\"$scratch/native-a\"" ]
done
[ "$(value .claude-team '.model')" = '"profile-model"' ]
[ "$(value .claude-team '.permissions.deny')" = '["Bash(sudo *)","Read(~/.ssh/**)"]' ]
[ -z "$(sync)" ]
printf '%s/\n' "$scratch/native-b" >"$scratch/bin/native-temp"
sync >/dev/null
for profile in .claude .claude-team .claude-ddb; do
	[ "$(value "$profile" '.sandbox.filesystem.allowWrite | .[]')" = "\"$scratch/native-b\"" ]
done

# Bad discovery must fail before touching installed settings.
before=$(cksum <"$scratch/profiles/.claude-team/settings.json")
printf '/\n' >"$scratch/bin/native-temp"
if sync >/dev/null 2>"$scratch/stderr"; then exit 1; fi
[ "$before" = "$(cksum <"$scratch/profiles/.claude-team/settings.json")" ]
printf 'Linux\n' >"$scratch/bin/platform"
sync >/dev/null
[ "$(value .claude-team '.sandbox | has("filesystem")')" = false ]

# A host that opted in runs unrestricted; removing the marker restores hardening.
guards='[.hooks.PreToolUse[]?.hooks[].command | select(test("inline-guard|block-git-push"))] | length'
rm_guard='[.hooks.PreToolUse[]?.hooks[].command | select(test("Use trash instead of rm"))] | length'
mkdir -p "$scratch/profiles/.agents"
: >"$scratch/profiles/.agents/yolo"
sync >/dev/null
[ "$(value .claude-team '.permissions.defaultMode')" = '"bypassPermissions"' ]
[ "$(value .claude-team '.permissions | has("ask") or has("allow")')" = false ]
denied() { [ "$(value .claude-team ".permissions.deny | index(\"$1\") != null")" = "$2" ]; }
denied 'Bash(sudo *)' true
denied 'Bash(git push *--force*)' true
denied 'Bash(*Library/Keychains*)' true
denied 'Read(~/.ssh/**)' false
[ "$(value .claude-team '.sandbox')" = '{"enabled":false}' ]
[ "$(value .claude-team "$guards")" = 0 ]
[ "$(value .claude-team "$rm_guard")" = 1 ]
[ "$(value .claude-team '.hooks.Notification | length > 0')" = true ]
[ "$(value .claude-team '.model')" = '"profile-model"' ]
rm -f "$scratch/profiles/.agents/yolo"
sync >/dev/null
[ "$(value .claude-team '.permissions.deny | index("Bash(sudo *)") != null')" = true ]
[ "$(value .claude-team '.sandbox.enabled')" = true ]
[ "$(value .claude-team "$guards")" = 2 ]

# Invalid installed JSON fails loudly and leaves the file and directory untouched.
printf '{ broken' >"$scratch/profiles/.claude/settings.json"
result=0
sync >/dev/null 2>"$scratch/stderr" || result=$?
[ "$result" = 1 ]
grep -q 'Cannot merge' "$scratch/stderr"
[ "$(cat "$scratch/profiles/.claude/settings.json")" = '{ broken' ]
[ -z "$(find "$scratch/profiles/.claude" -name '.settings.*')" ]

printf 'PASS: fresh install, merge precedence, retired keys, hook migration, native temp discovery/replacement, backup, idempotence, yolo opt-in and invalid JSON\n'
