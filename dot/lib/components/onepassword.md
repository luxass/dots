# 1Password

On macOS, Homebrew installs the 1Password app and CLI (packages/bundle). On every
platform, the onepassword component reports [app preferences](#preferences) that differ.

## Ubuntu and Debian

Run `dot init --only packages,onepassword` on a fresh machine. The base list
provides curl, CA certificates, and gpg. The [CLI instructions](https://developer.1password.com/docs/cli/get-started/)
and [Linux package instructions](https://support.1password.com/install-linux/)
use the vendor's stable main repository at
`https://downloads.1password.com/linux/debian/amd64`.
The signing key fingerprint is `3FEF9748469ADBE15DA7CA80AC2D62742012EA22`.
The apt source trusts this key through Signed-By. The vendor also supplies a
debsig package signature policy and keyring for `AC2D62742012EA22`.

Dot downloads missing app and CLI packages from the vendor index. It installs the
archives with Ubuntu sources enabled for dependencies. Setup does not change SSH forwarding.
Dot init offers to open the app for the sign-in. For `--no-root`, prepare the repository and packages
as root first. Use `dot update` for apt upgrades. Selecting only `onepassword`
ensures both packages are present. If setup fails, inspect the reported source or key
conflict before retrying `dot init --only onepassword`. Reverting dot does not
remove the system package, source, keyrings, or policy.

## Arch Linux

On Arch Linux, the onepassword component installs both the app and CLI.
Arch's repositories have neither, so dot builds pacman packages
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

## Preferences

`ONEPASSWORD_PREFERENCES` in [onepassword.sh](onepassword.sh) lists the app
preferences every desktop should have. `dot init`, `dot update`, and `dot doctor`
read the app's settings.json and warn about each preference that differs, with
where to change it. Change them in the app: Settings → Security
(`onepassword://settings/security`) and Settings → Developer
(`onepassword://settings/developers`).

Dot never writes settings.json. 1Password signs each setting it saves with a key
that is only available while the app is unlocked, and resets unsigned sensitive
settings to their default
([About the security of your 1Password desktop app settings](https://support.1password.com/settings-security/)).
On phantom, an auto-lock value edited in the file was removed at the next unlock.
MDM configuration profiles cover only some settings on macOS and none on Linux, and
none of the SSH agent or developer settings.

| Platform | Settings file |
| --- | --- |
| macOS | `~/Library/Group Containers/2BUA8C4S2C.com.1password/Library/Application Support/1Password/Data/settings/settings.json` |
| Linux | `~/.config/1Password/settings/settings.json` |

The app stores only changed settings. A missing key counts as its documented
default (the SSH agent is off; new installs of 8.12.50 and later approve once for
each app, for 8 hours). Other missing keys are reported as not set; changing the
setting in the app saves it.

On Linux, CLI integration needs Settings → Security → Unlock using system
authentication, and its prompts appear on the machine's own screen.

The SSH agent's key list, `~/.config/1Password/ssh/agent.toml`, is not managed.
Without it, the agent offers the keys in your Personal or Private vault
([SSH agent config file](https://www.1password.dev/ssh/agent/config)).

## SSH signing

To sign commits at the machine itself, turn on the app's SSH agent (Settings → Developer)
and see [Git](git.md#linux).
