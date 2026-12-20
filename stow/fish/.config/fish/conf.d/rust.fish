if test -f "$HOME/.cargo/env.fish"
    source "$HOME/.cargo/env.fish"
else if test -d "$HOME/.cargo/bin"
    # pacman's rustup lives in /usr/bin and writes no env.fish. cargo install
    # still puts commands here; the end of PATH keeps /usr/bin's rustup first.
    fish_add_path --global --append --path "$HOME/.cargo/bin"
end
