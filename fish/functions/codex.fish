function codex -w codex -d 'Codex CLI that Rex can resume'
    # Rex cannot bring back an account it has no command for.
    if not contains -- "$CODEX_HOME" '' "$HOME/.codex"
        set -fx RR_HOST ''
    end
    rexurrect-launch codex codex $argv
end
