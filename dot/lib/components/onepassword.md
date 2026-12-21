# 1Password

On macOS, Homebrew installs the 1Password app and CLI (packages/bundle).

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

Debian and Ubuntu are not covered yet.

To sign commits at the machine itself, turn on the app's SSH agent (Settings → Developer)
and see [Git](git.md#linux).
