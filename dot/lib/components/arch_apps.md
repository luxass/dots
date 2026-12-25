# Tools, apps, and fonts on Arch

Homebrew installs these tools, apps, and fonts on macOS. On Arch, dot uses official Arch
packages first, then the publisher's own Linux release. It does not use the Arch User
Repository (AUR) or install substitute apps.

| Tool | macOS | Arch |
| --- | --- | --- |
| Codex | Homebrew | pacman (`openai-codex`) |
| Bun, cloudflared, cosign, zizmor | Homebrew | pacman |
| Claude Code | Homebrew | `arch_apps`, from Anthropic's installer. It updates itself. |
| Actioneer, agent-repos, Git Credential Manager | Homebrew | `arch_apps`, from the publisher's GitHub releases |
| JetBrains Mono Nerd Font, Meslo LG Nerd Font, Monaspace | Homebrew | pacman |
| Monocraft, Monocraft Nerd Font | Homebrew | `arch_apps`, from the publisher |
| Visual Studio Code | Homebrew | `arch_apps`, from Microsoft. Arch's `code` package is a different build. |
| Yaak Beta | Homebrew | `arch_apps`, from the publisher. Arch's `yaak` package is the stable version. |
| Google Chrome | Homebrew | Not installed. Google has no Arch package. |

The other tools in [packages/bundle](../../../packages/bundle) and
[packages/bundle.work](../../../packages/bundle.work) that are not in `packages/pacman`,
such as Ansible, Terraform, and Slack, are for macOS only. Do not add them to Arch
unless asked.

## Install on an existing Arch desktop

```fish
dot init --only packages,arch_apps
```

Run the command in an interactive terminal with sudo access. The package step can
upgrade the whole system.

Older copies of Codex in pnpm's directory come first on PATH and hide the pacman package.
Remove one with `pnpm remove --global @openai/codex`.

Dot installs Git Credential Manager but does not set it as the Git helper on Linux.

## Change a pinned release

Dot links the pinned tools and apps into `~/.local/bin`, and fonts into the user font directory.
It does not replace an install that it does not manage. Dot applies new pinned versions
on init or update. To change one, update the version, URL, and SHA-256 together in the
[release files](../../platforms/linux/pacman/).
