-- Any error in this file makes Rex trust no resume rule. After an edit, run
-- `rex config check` and then `rex config reload`.

-- rexurrect: wake the recovery LaunchAgent as soon as this Rex server starts.
-- Printed by `rexurrect hook lua`; harmless under `rex config check` and reload.
if rex.exec and rex.exec.start then
	rex.exec.start({ "/opt/homebrew/bin/rexurrect", "agent", "wake" }, { detach = true })
end

-- disctui: command palette actions (rex/install.sh). A failure in that file is
-- logged instead of stopping this one.
local ok, err = pcall(function()
	dofile(os.getenv("HOME") .. "/.config/rex/disctui.lua")
end)
if not ok then
	rex.log("disctui.lua: " .. tostring(err))
end

-- What Rex may start again by itself after a server restart.
rex.set("resume.trust.slack", { command = { "slack-tooy" }, detect = true })

-- rexurrect: Claude Code, Codex, agy and omp, through the command you typed.
rex.set("resume.trust.rexurrect-launch", {
	command = {
		"rexurrect-launch",
		"resume",
		{ "claude", "codex", "agy", "omp" },
		rex.match.name,
		rex.match.uuid,
		rex.match.name,
		rex.match.name,
	},
})

-- Off while receipts from rexurrect 0.3 are still replayed: Rex's own rules
-- would start the same conversations without the account wrapper.
rex.set("resume.trust.claude", false)
rex.set("resume.trust.codex", false)
