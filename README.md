# dots

Personal dotfiles for macOS on Apple Silicon, x86_64 Ubuntu 26.04, and
x86_64 Arch Linux (EndeavourOS) desktops, managed with GNU Stow and the `dot` CLI.

## Setup on macOS

Install [Homebrew](https://brew.sh) first. Then clone the repository, run setup,
and put `dot` on PATH:

```fish
git clone git@github.com:luxass/dots.git ~/dots
cd ~/dots
./dot/bin/dot init
./dot/bin/dot link
```

Setup installs packages, links configuration, and sets up runtimes and hooks,
one component at a time. It asks whether to install the work packages.
`dot link` creates `~/.local/bin/dot`, and Fish puts `~/.local/bin` on PATH.

Restart the terminal after setup changes the login shell to Fish.
Rust setup is optional. Setup offers rustup from `https://sh.rustup.rs` if missing;
on Arch Linux rustup comes from pacman, and setup sets the stable toolchain as the default.
Fish loads `~/.cargo/env.fish` when present. `dot doctor` checks for rustup.
Authenticate apps separately. Credentials are not part of these dotfiles.

The [platform guide](dot/README.md#platform-ownership) maps shared components to
`dot/platforms/macos/`, `dot/platforms/linux/apt/` (Ubuntu and Debian), and
`dot/platforms/linux/pacman/` (Arch and EndeavourOS). Linux never needs Homebrew.

## Desktop tools

All three desktops get the [1Password app and CLI](dot/lib/components/onepassword.md),
[local fonts](dot/lib/components/fonts.md), [browse](dot/lib/components/browse.md)
and [Cua Driver](dot/lib/components/cua.md) by default. Supply licensed fonts
separately. At the end, setup offers the sign-ins and permissions only you can do.
To leave out a tool, use `--skip`, for example `dot init --skip browse,cua`.
Linux setup does not change GNOME or KDE preferences.

## Setup on Ubuntu

Ubuntu desktops use apt instead of Homebrew. Your account needs sudo.
Install Git, then run the same commands:

```fish
sudo apt-get update; and sudo apt-get install -y git curl
git clone https://github.com/luxass/dots.git ~/dots
cd ~/dots
./dot/bin/dot init
./dot/bin/dot link
```

Setup installs [packages/apt](packages/apt), then starship, mise, uv, and git-credential-github-app into
`~/.local/bin` (the `linux_extras` component). macOS-only components such as Homebrew
and Cua Driver are skipped. Log in again after setup changes the login shell to Fish.
A tool that an image preinstalls in `~/.local/bin`, such as exeuntu's pi, stays in place.
The copy dot manages comes first on PATH.
Setup installs the [1Password app and CLI](dot/lib/components/onepassword.md) from the signed apt repository.
It does not launch the desktop app or sign you in.
Enable the 1Password SSH agent locally and open a new Fish terminal. For remote work,
[forward the agent for one session](dot/lib/components/git.md#linux).

## Setup on Arch / EndeavourOS

Arch Linux and distributions built on it, such as EndeavourOS, use pacman.
Your account needs sudo. Install Git, then run the same commands:

```fish
sudo pacman -Syu --needed git curl
git clone https://github.com/luxass/dots.git ~/dots
cd ~/dots
./dot/bin/dot init
./dot/bin/dot link
```

Setup installs [packages/pacman](packages/pacman), which includes starship, mise, uv,
rustup, and Fisher, then git-credential-github-app into `~/.local/bin`, and builds
[1Password](dot/lib/components/onepassword.md): the CLI and desktop app.
Arch does not support partial upgrades, so dot never runs `pacman -Sy` without `-u`.
`dot init` runs a full system upgrade (`pacman -Syu`) before it installs missing packages,
and `dot update` runs one when packages are outdated.
Rex comes from Superlogical's pacman repository, and its installer upgrades the system too.
See [packages](dot/lib/components/packages.md#arch-linux) for the details.
The [Arch apps guide](dot/lib/components/arch_apps.md) lists the tools, apps, and fonts
that dot adds on Arch, and what differs from macOS.
Log in again after setup changes the login shell to Fish.
For SSH and commit signing on the desktop, enable the 1Password SSH agent and open a new Fish terminal.
For remote work, [forward the agent for one session](dot/lib/components/git.md#linux).

`dot --no-root` never runs sudo. A step that needs root fails and names what
needs it. Ansible uses it on phantom after it has done those steps as root.

## Everyday commands

```fish
dot update                  # Pull, then update every component
dot update --only rex,pi    # Update some components
dot doctor                  # Check every component, including a secret scan
dot components              # What dot manages, in run order
dot stow                    # Re-link the Stow packages
dot package add ripgrep     # Install a package and add it to packages/bundle (or apt, or pacman)
dot check-packages          # Report missing packages
dot skills-check            # Show the age of each shared skill (needs Blood)
dot help                    # All commands and global options
```

`init`, `update`, and `doctor` take `--only` and `--skip` with component names.
`init` and `update` also take `--dry-run`. `doctor --strict` also exits 1 when an
optional component's check fails.
`dot update` upgrades every outdated Homebrew or apt package without asking.
On Arch, it runs a full system upgrade (`pacman -Syu`).
`dot stow` backs up blocking files before replacing them.
See [managed links](dot/lib/components/stow.md) for backup locations and recovery notes.
[dot/README.md](dot/README.md) explains how the CLI works.

## Component references

Instructions live beside each component's implementation:

- [Homebrew, apt, and pacman packages](dot/lib/components/packages.md)
- [Managed links and local state](dot/lib/components/stow.md)
- [Git identities and signing](dot/lib/components/git.md)
- [Fish and plugins](dot/lib/components/fish.md)
- [JavaScript runtimes and install policy](dot/lib/components/pnpm.md)
- [Shared Agent Skills](dot/lib/components/skills.md)
- [Blood](dot/lib/components/blood.md)
- [Skill lock age report](tools/skill-lock-report/README.md), a small Blood program
- [Pi and Plannotator](dot/lib/components/pi.md)
- [Cua Driver](dot/lib/components/cua.md)
- [browse](dot/lib/components/browse.md)
- [macOS settings](dot/platforms/macos/macos_defaults.md)
- [Rex](dot/lib/components/rex.md)
- [GitHub CLI](dot/lib/components/gh.md)

## Contributing safely

Edit configuration under `stow/`, not through linked HOME paths.
Keep credentials, private identities, sessions, and generated state outside the checkout.
Use Socket Firewall for package installs, such as `sfw pnpm install`.
Run `dot secret-scan` before publishing. It does not scan ignored files or Git history.

See [AGENTS.md](AGENTS.md) for repository layout, development rules, and validation.
