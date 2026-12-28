function codex-api -w codex -d 'Codex CLI using the API-key account'
    # Codex refuses a second --model, and a resumed conversation keeps its own.
    set -l model --model gpt-6.2-cyber
    if string match -qr -- '^(-m|--model(=|$)|resume$|fork$)' $argv
        set model
    end
    env CODEX_HOME="$HOME/.codex-api" rexurrect-launch codex codex-api $model -c daybreak=true $argv
end
