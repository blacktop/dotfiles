function codex-api -w codex -d 'Codex CLI using the API-key account'
    env CODEX_HOME="$HOME/.codex-api" rexurrect-launch codex codex-api \
        -c 'model="gpt-6.2-cyber"' -c 'model_reasoning_effort="high"' -c daybreak=true $argv
end
