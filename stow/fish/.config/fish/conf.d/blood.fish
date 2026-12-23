# Linux only: Homebrew puts blood on PATH on macOS. The end of PATH keeps the
# managed order (paths.fish, pnpm.fish) first.
if test -d "$HOME/.blood/bin"
    fish_add_path --global --append --path "$HOME/.blood/bin"
end
