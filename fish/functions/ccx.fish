function ccx --description "Run one non-interactive claude prompt with permission checks off"
    claude --dangerously-skip-permissions -p $argv
end
