# 1Password

On macOS, Homebrew installs the 1Password app and CLI (packages/bundle).

## Ubuntu and Debian

Run `dot init --only packages,onepassword` on a fresh machine. The base list
provides curl, CA certificates, and gpg. The [CLI instructions](https://developer.1password.com/docs/cli/get-started/)
and [Linux package instructions](https://support.1password.com/install-linux/)
use the vendor's stable main repository at
`https://downloads.1password.com/linux/debian/<architecture>` (amd64, arm64, armhf).
The signing key fingerprint is `3FEF9748469ADBE15DA7CA80AC2D62742012EA22`.
The apt source trusts this key through Signed-By. The vendor also supplies a
debsig package signature policy and keyring for `AC2D62742012EA22`.

Only `1password-cli` is installed. Setup does not install the app, sign in,
or change SSH forwarding. For `--no-root`, prepare the repository and package
as root first. Use `dot update` for apt upgrades. Selecting only `onepassword`
ensures the CLI is present. If setup fails, inspect the reported source or key
conflict before retrying `dot init --only onepassword`. Reverting dot does not
remove the system package, source, keyrings, or policy.

## Arch Linux

On Arch Linux, the onepassword component installs the `op` CLI on every machine, and
the app on machines with a desktop: a display manager is enabled
(`/etc/systemd/system/display-manager.service` exists). Arch's default boot target is
`graphical.target` even without one, so dot does not use it. Arch's repositories have neither, so dot builds pacman packages
with makepkg as you, then installs them with `pacman -U` as root:

- **1password (the app):** 1Password's own AUR package. Before it builds, dot checks
  that the AUR lists 1Password as the maintainer, and that the checkout's .SRCINFO
  downloads only from downloads.1password.com and accepts only 1Password's signing key.
  makepkg then checks the tarball's signature.
- **1password-cli (op):** the AUR's package is not 1Password's, and its install script
  runs as root, so dot builds its own from
  [packages/pkgbuild/1password-cli](../../../packages/pkgbuild/1password-cli/PKGBUILD).
  It checks the download's sha256 and checks op.sig against 1Password's key. To update
  op, set `pkgver` and `sha256sums` there from the new release.

Dot imports 1Password's signing key (fingerprint `3FEF9748469ADBE15DA7CA80AC2D62742012EA22`)
into your GnuPG keyring, where makepkg looks for it, only after checking the fingerprint.

Dot init and dot update rebuild a package when it is missing or older than the AUR's
version or the PKGBUILD's. Doctor checks that the packages are installed.

`dot build-packages DIR` builds what is missing or outdated and prints the package files,
without installing them or using root. Ansible uses it on phantom, installs the files
as root, then runs `dot --no-root`.

## SSH signing

To sign commits at the machine itself, turn on the app's SSH agent (Settings → Developer)
and see [Git](git.md#linux).
