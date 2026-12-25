# Homebrew, apt, and pacman packages

Dot picks the package manager from the platform ([platform.sh](../platform.sh)):
Homebrew on macOS, apt on Debian and Ubuntu, and pacman on Arch Linux. Distributions
built on Arch, such as EndeavourOS, say `ID_LIKE=arch` in /etc/os-release and use pacman too.
Other systems have no package step.
Package declarations live in [packages/](../../../packages/):

- packages/bundle is the macOS base list. Every Mac installs it.
- packages/bundle.work is the optional macOS work list. It takes formulas only. Casks belong in the
  base list. The file does not exist now. `dot package add NAME brew work` creates it.
- packages/apt is the Debian and Ubuntu list: one apt package per line, `#` starts a comment.
- packages/pacman is the Arch Linux list, in the same format. It shares the core
  tools in packages/apt and adds Bun and fonts. Its header lists package names that differ.
  There is no Linux work list. See [Arch apps](arch_apps.md) for apps that Arch does not package.

[mise](mise_tools.md) installs the command-line tools that every OS shares, such as Claude Code
and Codex. Do not add those tools to these lists.

On macOS, install Homebrew by hand first. If it is missing, dot prints the official install command.

## Debian and Ubuntu

Dot init runs apt-get update, then installs packages/apt in one batch through sudo
(or directly as root). Dot update runs apt-get update, then apt-get upgrade, which
never removes packages. `dot package remove` runs apt-get remove, never purge or autoremove.
Some Debian names differ from the commands: bat installs batcat and fd-find installs fdfind.
[conf.d/linux.fish](../../../stow/fish/.config/fish/conf.d/linux.fish) adds bat and fd aliases.

## Tools the Linux package lists lack

Tools that apt lacks come from the Linux-only linux_extras component
([linux_extras.sh](linux_extras.sh)): starship, mise, and uv, from each project's
official installer into ~/.local/bin. Dot update runs mise self-update and uv self update,
and reinstalls starship when GitHub has a newer release. Fisher is the [fish](fish.md) component's job.
On Arch Linux, packages/pacman installs starship, mise, and uv, as Homebrew does on macOS,
and pacman upgrades them. There linux_extras installs only git-credential-github-app,
which no distribution packages.

## Arch Linux

Arch does not support partial upgrades. A partial upgrade is new package lists
without the upgrade that goes with them: then the next install can bring in a
package built for newer libraries than the machine has. So dot never runs
`pacman -Sy` without `-u`. Every pacman call that changes the system goes through sudo
(or runs directly as root).

- Dot init checks packages/pacman against `pacman -Qq`. When every package is
  installed, it changes nothing and needs no root. Otherwise it runs
  `pacman -Syu --noconfirm` first, which refreshes the package lists and upgrades the
  whole system, then installs packages/pacman in one batch with
  `pacman -S --needed --noconfirm`.
- A list upgrade runs one full upgrade if any installed entry is outdated. It skips missing entries.
- Dot update asks `checkupdates` (below) for upgradable packages and runs
  `pacman -Syu --noconfirm`, a full system upgrade, only when there are some. An
  up-to-date system needs no root.
- `dot package update` upgrades with `pacman -Syu` too, even for one package or one list.
  pacman cannot upgrade one package alone safely.
- `dot package remove` runs `pacman -R`. It never removes dependencies (`-s`) and keeps
  changed configuration files as .pacsave (no `-n`).
- Doctor and `dot check-packages` read `pacman -Qq`. They need no root.

Dot lists upgradable packages, as `dot package update NAME` does, with `checkupdates`
from pacman-contrib (in packages/pacman). It downloads the package lists into a temporary
copy of pacman's database, so its answer is current, and the system's own lists stay as
they are: no partial upgrade. It needs fakeroot, which base-devel provides. Before those
are installed, as before the first `dot init`, dot falls back to `pacman -Qu` and warns.
`pacman -Qu` reads the package lists of the last refresh and downloads nothing, so its
answer may be stale.

### Copies in ~/.local/bin

A copy of starship, mise, or uv in ~/.local/bin, from a manual install or an older setup,
hides pacman's copy, because PATH puts ~/.local/bin first, and nothing updates it.
On pacman systems, init, update, and doctor warn about each starship, mise, uv, or uvx
in ~/.local/bin. Dot cannot tell who installed a copy, so it never deletes one.
If dot installed it, remove it, for example with `rm ~/.local/bin/starship`.

On Arch, bat and fd install the usual bat and fd commands, so conf.d/linux.fish adds no aliases.
Debian's locales package has no Arch entry: glibc ships the locales on Arch.

## Install and update on macOS

Dot init runs brew bundle for the base list. Brew bundle can also upgrade listed packages
that are outdated. Then dot init asks whether to install the work list. The default is no.
Dot does not save the answer, so it asks again on each run.

Dot update runs brew update, then upgrades every outdated Homebrew package without asking.
This includes installed packages that are not in a list. Use `dot update --skip packages` to skip it.
If a Brewfile lists a package that is not installed, run `dot init --only packages`.
`dot update` upgrades installed packages. It does not install missing packages from the lists.

Homebrew's automatic cleanup and autoremove stay off for every change dot makes.
Dot never runs brew cleanup.

## Manage packages

Use dot package help for full syntax:

```fish
dot package list
dot package add ripgrep
dot package add docker cask
dot package add kubectl brew work
dot package add htop apt          # Debian and Ubuntu: adds to packages/apt
dot package add htop pacman       # Arch Linux: adds to packages/pacman
dot package remove docker
dot package update all base
```

- add installs the package, then adds it to a list in sorted order. A failed install leaves the list unchanged.
- remove takes the package out of the lists, then asks before uninstalling it. The default is no.
  With a list name (`dot package remove kubectl work`) it edits only that list, and it does not
  offer the uninstall while another list still has the package.
- add and remove replace a list file only after the new content is complete, so a failed write
  leaves the list as it was.
- update upgrades one package, one list, or every outdated package.

The type is detected when you omit it. If a name matches both a formula and a cask,
detection picks the formula, so pass cask to add the cask.

## Inspect package state

```fish
dot check-packages
dot retry-failed
```

Check-packages reports installed and missing packages for each list.
Doctor warns about missing packages but does not fail for them.
If packages fail during dot init, dot records them in failed-packages/ under the local
dot state directory. The default is ~/.local/state/dot/failed-packages/. It is never in Git.
`dot retry-failed` tries those packages again and shows each Homebrew, apt, or pacman error.
If any package still fails, dot saves a complete replacement record before removing the old records.
If dot cannot save the replacement, it reports the error and leaves the old records in place.
