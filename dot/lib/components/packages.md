# Homebrew and apt packages

Dot picks the package manager from the platform ([platform.sh](../../platform.sh)):
Homebrew on macOS, apt on Debian and Ubuntu. Other systems have no package step.
Package declarations live in [packages/](../../../packages/):

- packages/bundle is the macOS base list. Every Mac installs it.
- packages/bundle.work is the macOS work list. It takes formulas only. Casks belong in the base list.
- packages/apt is the Debian and Ubuntu list: one apt package per line, `#` starts a comment.
  There is no Linux work list.

On macOS, install Homebrew by hand first. If it is missing, dot prints the official install command.

## Linux

Dot init runs apt-get update, then installs packages/apt in one batch through sudo
(or directly as root). Dot update runs apt-get update, then apt-get upgrade, which
never removes packages. `dot package remove` runs apt-get remove, never purge or autoremove.
Some Debian names differ from the commands: bat installs batcat and fd-find installs fdfind.
[conf.d/linux.fish](../../../stow/fish/.config/fish/conf.d/linux.fish) adds bat and fd aliases.

Tools that apt lacks come from the Linux-only linux_extras component
([linux_extras.sh](linux_extras.sh)): starship, mise, and uv, from each project's
official installer into ~/.local/bin. Dot update runs mise self-update and uv self update,
and reinstalls starship when GitHub has a newer release. Fisher is the [fish](fish.md) component's job.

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
dot package add htop apt          # Linux: adds to packages/apt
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
`dot retry-failed` tries those packages again and shows each Homebrew or apt error.
If any package still fails, dot saves a complete replacement record before removing the old records.
If dot cannot save the replacement, it reports the error and leaves the old records in place.
