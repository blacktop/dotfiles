function codex-api -w codex -d 'Codex CLI using the API-key account'
    # Codex refuses a second --model, and a resumed conversation keeps its own.
    set -l model
    string match -qr -- '^(-m|--model(=|$)|resume$|fork$)' $argv
    or set model --model gpt-6.2-cyber
    env CODEX_HOME="$HOME/.codex-api" rexurrect-launch codex codex-api $model -c daybreak=true $argv
end
