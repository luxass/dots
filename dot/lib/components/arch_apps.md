# MacBook app parity on Arch

Dot installs the same tools where Arch has a supported source. It uses official Arch
packages first, then signed vendor repositories or first-party releases. It does not
use the Arch User Repository (AUR) or install substitute apps.

## Install on an existing Arch desktop

From the Arch host, run:

```fish
dot init --only packages,chatgpt,arch_apps
```

Run the command in an interactive terminal with sudo access. The package step can
upgrade the whole system. If pnpm and Socket Firewall are absent, include `pnpm` in
the component list. Run `dot doctor --only packages,chatgpt,arch_apps` to report what
is still missing.

- The [pacman list](../../../packages/pacman) includes Actionlint, Ansible, AWS CLI v2,
  Azure CLI, Bun, Cloudflared, Cosign, Discord, Google Cloud CLI, Spotify Launcher,
  Terraform, zizmor, and three font packages. Spotify Launcher downloads the signed
  Spotify client on first launch.
- The [ChatGPT component](chatgpt.sh) runs OpenAI's [Arch preview installer][chatgpt].
  Dot verifies the script against a reviewed checksum before it grants root access.
  The script sets up OpenAI's signed pacman repository and prompts for a full system
  upgrade. Pacman owns updates after the first install. For an Ansible run with
  `--no-root`, install ChatGPT once from an interactive terminal on the host.
- The `arch_apps` component installs Anthropic's native Claude Code and OpenAI's
  Codex CLI. Anthropic manages Claude Code updates. For Codex updates, use
  `sfw pnpm add --global --ignore-scripts '@openai/codex@*'`. Dot keeps the package
  release-age rule and disables lifecycle scripts.
- Dot checks the pinned publisher releases of Actioneer, agent-repos, Git Credential
  Manager, SwiftLint, Microsoft Visual Studio Code, Anomaly Hex, Yaak Beta, and both
  Monocraft fonts. It links commands into `~/.local/bin` and fonts into the user font
  directory, `~/.local/share/fonts` by default. Launch desktop releases with `code`,
  `hex`, and `yaak`. Dot does not change your Git helper or set up app logins.
  It does not replace existing unmanaged installs.

Dot applies new pinned versions on init or update. To change one, update the version,
URL, and published SHA-256 together in the [release files](../../platforms/linux/pacman/).
If OpenAI changes its root installer, review the new script and update its checksum
in [chatgpt.sh](chatgpt.sh). Do not run a changed script with root access without review.

## What differs from macOS

| Tool | Difference |
| --- | --- |
| AWS CLI | Arch uses `aws-cli-v2`, not the v1 `aws-cli` package. |
| Google Cloud CLI | Arch provides `gcloud` and `bq`, but not `gsutil`. |
| SwiftLint | The Linux release does not provide Apple SDKs or a Swift toolchain. |
| Bettershot, Tinycast, OrbStack | No publisher-supported Linux editions. |
| Chrome, Slack | The vendors do not provide supported native Arch packages. Dot does not repackage their DEB or RPM packages. |
| CocoaPods, Swiftly | CocoaPods needs Xcode for the Apple build workflow. Swiftly does not list Arch as a supported Linux distribution. |
| Anomaly Hex | Dot installs the publisher's executable without adding an autostart entry or a systemd user unit. Arch's `hex` package is a different tool. |
| Yaak Beta | Dot extracts the publisher's beta AppImage without mounting it. Arch's `yaak` package is stable. |
| Steam | Left out by request. Arch provides `multilib/steam` for manual installs. |
| Helm, K9s, Kind, kubectl | These are in the optional MacBook work list, not the default MacBook or Arch setup. |

[chatgpt]: https://learn.chatgpt.com/docs/linux/linux-app#install-on-arch-linux
