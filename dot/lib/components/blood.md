# Blood

[Blood](https://github.com/anomalyco/blood) is a systems programming language. It is early
pre-alpha, with no backward compatibility before 1.0. Its cryptography and TLS are unaudited.

## Install and update

| Platform | Source | Updates |
| --- | --- | --- |
| macOS | `anomalyco/tap/blood` in [packages/bundle](../../../packages/bundle) | Homebrew, through `dot update` |
| Ubuntu, Arch | Official installer into `~/.blood`, through the `blood` component | `blood update`, through `dot update` |

Upstream offers no Linux package for the compiler. The installer checks the release archive against the
release's SHA-256 list before it unpacks it. Dot downloads the installer to a file first.
On macOS, do not run `blood update`; Homebrew owns that copy.

Blood calls Clang 16 or newer to build programs. On Linux, `clang` and `lld` are in
[packages/apt](../../../packages/apt) and [packages/pacman](../../../packages/pacman).
On macOS, it uses the Xcode Command Line Tools.

[conf.d/blood.fish](../../../stow/fish/.config/fish/conf.d/blood.fish) adds `~/.blood/bin`
to the end of PATH. Open a new Fish terminal after the first install, then try it:

```fish
blood new hello; and cd hello
blood test
blood run
```

## Agent skill

The `blood` skill in [shared/agents/skills/blood/](../../../shared/agents/skills/blood/) comes
from the Blood repository and teaches agents the syntax of one release. After a Blood release,
update it with `sfw pnpx skills update blood`. See [Shared Agent Skills](skills.md).

## Remove Blood

On Linux, delete `~/.blood`. On macOS, run `dot package remove anomalyco/tap/blood`.
