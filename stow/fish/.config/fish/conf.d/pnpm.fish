# Standalone pnpm and pnpm-managed runtime binaries. First on PATH, ahead of
# ~/.local/bin (paths.fish), so the pi dot manages wins over another copy.
set -gx PNPM_HOME "$XDG_DATA_HOME/pnpm"
fish_add_path --global --move --path "$PNPM_HOME/bin"
