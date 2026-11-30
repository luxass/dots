# dot uses the same PATH order (dot/lib/managed-path.sh): PNPM_HOME/bin first,
# then ~/.local/bin. --move fixes the order even when the login environment
# already lists ~/.local/bin, as exe.dev's exeuntu image does with its own pi
# there. pnpm.fish loads after this file and moves PNPM_HOME/bin in front.
fish_add_path --global --move --path "$HOME/.local/bin"
fish_add_path "$GOPATH/bin"
