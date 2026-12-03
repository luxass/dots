# XDG base directories
set -gx XDG_CACHE_HOME "$HOME/.cache"
set -gx XDG_CONFIG_HOME "$HOME/.config"
set -gx XDG_DATA_HOME "$HOME/.local/share"
set -gx XDG_STATE_HOME "$HOME/.local/state"

# Node REPL behavior
set -gx NODE_REPL_HISTORY "$HOME/.node_history"
set -gx NODE_REPL_HISTORY_SIZE 32768
set -gx NODE_REPL_MODE sloppy

# Managed runtime locations
set -gx GOPATH "$HOME/go"

# ripgrep reads no config file unless this points at one (stow/ripgrep)
set -gx RIPGREP_CONFIG_PATH "$XDG_CONFIG_HOME/ripgrep/config"
