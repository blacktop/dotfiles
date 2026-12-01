#!/bin/sh
set -o errexit -o nounset

echo "$(gum style --bold --foreground "#6F08B2" " ⇒ ") $(gum style --bold "Setup Rust")"

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=privacy/env.sh
. "$script_dir/../privacy/env.sh"
# Homebrew ships rustup and its tool proxies, without rustup-init.
brew install rustup
rustup_prefix=$(brew --prefix rustup)
export PATH="$HOME/.cargo/bin:$rustup_prefix/bin:$PATH"
COMPLETIONS_DIR="$HOME/.config/fish/completions"

set -x
mkdir -p "$COMPLETIONS_DIR"
rustup default stable
rustup install nightly --component rust-analyzer
rustup update
rustup completions fish >"$COMPLETIONS_DIR/rustup.fish"
rustup component add rust-src rustfmt clippy rust-analyzer

# Use the official tap: the crates.io package named kache is unrelated.
brew install kunobi-ninja/kunobi/kache
# The login service keeps the daemon outside agent sandboxes; without it, a
# sandboxed kache command starts a daemon confined to that agent's sandbox.
kache init --yes

# Dependency cooldown: resolution skips crate versions published in the last
# three days, when most malicious releases are caught. An existing value is kept.
set_publish_cooldown() {
    config=$1
    setting='global-min-publish-age = "3 days"'
    if grep -q '^global-min-publish-age' "$config" 2>/dev/null; then
        return 0
    fi
    if grep -q '^\[registry\]' "$config" 2>/dev/null; then
        awk -v setting="$setting" '{ print } /^\[registry\]/ { print setting }' \
            "$config" >"$config.tmp"
        mv "$config.tmp" "$config"
    else
        printf '\n[registry]\n%s\n' "$setting" >>"$config"
    fi
}
set_publish_cooldown "${CARGO_HOME:-$HOME/.cargo}/config.toml"

# Smaller debug builds: line tables for our own crates, no debug information
# for dependencies. Measured 41% smaller on macho-rs; backtraces keep file and
# line. An existing [profile.dev] section is kept as it is.
set_dev_profile() {
    config=$1
    if grep -q '^\[profile\.dev\]' "$config" 2>/dev/null; then
        return 0
    fi
    printf '\n[profile.dev]\ndebug = "line-tables-only"\n\n[profile.dev.package."*"]\ndebug = false\n' >>"$config"
}
set_dev_profile "${CARGO_HOME:-$HOME/.cargo}/config.toml"

# Optional scheduled cleanup of large, inactive Rust target directories.
should_install_cargo_cleaner() {
    case "$(printf '%s' "${SETUP_CARGO_CLEANER:-}" | tr '[:upper:]' '[:lower:]')" in
    1 | true | yes | y) return 0 ;;
    0 | false | no | n) return 1 ;;
    esac

    [ -t 0 ] && [ -t 1 ] && command -v gum >/dev/null 2>&1 || return 1
    gum confirm --default=false \
        "Install cargo-clean-big-targets? Daily cleanup of inactive Rust targets: over 10 GiB after 14 days, agent-lane builds over 256 MiB after 3 days."
}

if should_install_cargo_cleaner; then
    "$script_dir/install-cargo-cleaner.sh"
else
    printf '%s\n' 'Skipping cargo-clean-big-targets (set SETUP_CARGO_CLEANER=yes to enable non-interactively)'
fi
