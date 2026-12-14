function agy -w agy -d 'Antigravity CLI with Rex receipt ownership'
    # agy hands its whole environment to every command it runs, so drop names
    # holding KEY, SECRET or TOKEN (Codex's default excludes), PASSWORD or
    # CREDENTIAL, and 1Password's OP_SESSION_ logins. MCP servers keep the keys
    # in agy's MCP config.
    set -l pattern 'key|secret|token|password|credential|^op_session_'
    set -l secrets (set --names --export | string match -rie $pattern)
    env -u$secrets rexurrect-launch agy agy $argv
end
