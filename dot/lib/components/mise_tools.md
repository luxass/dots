# Shared command-line tools

mise installs these tools the same way on macOS, Ubuntu, and Arch: Claude Code, Codex,
agent-repos, Actioneer, Git Credential Manager, zizmor, cosign, and cloudflared.
The list is [config.toml](../../../stow/mise/.config/mise/config.toml), which Stow links
to `~/.config/mise/config.toml`.

```fish
dot init --only stow,mise_tools
dot update --only mise_tools
```

Dot update installs new list entries, then upgrades every tool to its latest release.
Claude Code's own updater is off in its [settings](../../../stow/claude/.claude/settings.json),
because mise owns the version.

## Add a tool

Add it to config.toml, and add its command to `MISE_TOOL_COMMANDS` in
[mise_tools.sh](mise_tools.sh). Doctor checks each command in that array.

## Remove older copies

Dot does not uninstall copies from Homebrew, pnpm, or `~/.local/bin`. It warns about
copies in `~/.local/bin` and in pnpm's directory, because they can come first on PATH.

## Git Credential Manager

On macOS, [macos.conf](../../../stow/git/.config/git/macos.conf) uses the copy from mise.
Run `dot init --only stow,mise_tools` before you uninstall the Homebrew cask.
On Linux, dot installs it but does not set it as the Git helper.
