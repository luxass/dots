# Rex

Rex is not installed through Homebrew. Dot init offers a missing-app installation from
the Bleeding Edge appcast defined in [paths.sh](../paths.sh).
It validates the signature, team ID, bundle ID, and notarization before installing.
Dot identifies Rex by its bundle ID, the identifier inside the app. It uses the ID
in the disk image and when looking in `/Applications` and `~/Applications`.
The app name does not matter. Dot doctor warns if it finds more than one installed copy.
Dot never replaces an existing app. Rex updates itself. Dot never launches or restarts it.
Dot update only configures Rex. It never installs or updates the app.
The [official guide](https://www.superlogical.com/rex/docs/installation) is the fallback.

## Linux (Debian, Ubuntu, and Arch)

On Linux, Rex is the `rex` CLI on PATH (or in `REX_BIN_DIR`). Ubuntu has an unrelated
Perl package that is also named rex, "(R)?ex". Dot accepts a rex only when dpkg names
Superlogical as the package maintainer, or when `rex version` prints `rex <version>`.

If Superlogical's Rex is missing and the system uses apt or pacman, dot init offers to install it.
Dot downloads Superlogical's [installer](https://pkgs.superlogical.com/rex/install.sh)
into a new temporary directory and runs it with `--channel snapshot`, the Linux
equivalent of the Bleeding Edge appcast. Then dot deletes the directory.
The installer uses sudo. On apt, it adds a signed apt repository, pins rex against the Perl
package, and installs rex. On pacman, it adds Superlogical's signing key to pacman's keyring,
writes the signed `[rex]` repository to /etc/pacman.d/rex.conf, includes that file from
/etc/pacman.conf, and runs `pacman -Syu --needed --noconfirm rex rex-keyring`. That command
also upgrades the rest of the system, as Arch requires, and dot says so before it asks.
The system package manager then owns updates, so dot never upgrades Rex itself:
`dot update` upgrades it with the rest of the system.

The rex step checks init.lua and reloads it if a server runs. App preferences, theme
import, and Remote Control need the macOS app, so dot skips them. If the account has a
systemd user session, the step offers `rex server install`, which starts a server at boot.
Dot sets XDG_RUNTIME_DIR to /run/user/UID when an SSH session leaves it unset.
Without a user session, start a server with `rex server start`.
Terminfo and agent setup work as below. Doctor warns, rather than fails, when Rex or
its user server is missing. It fails when the configuration is invalid.

## Link configuration and themes

Launch Rex once to install its bundled CLI, then run dot update --only rex.
[init.lua](../../../stow/rex/.config/rex/init.lua) loads the shortcut and theme modules.
[macos-defaults.conf](../../../stow/rex/.config/rex/macos-defaults.conf) defines app preferences.
The theme pair uses Catppuccin Macchiato and Latte and follows macOS appearance.
Rex uses Relay Mono at size 14 without ligatures.
On a new Mac, [install the prebuilt Relay Mono faces](../../platforms/macos/fonts.md) before applying the Rex preferences.

Dot stow only links the files. The rex step in dot init and dot update checks init.lua,
reloads it if Rex is running, and writes app preferences.
Remote Control stays enabled for rex do actions.
Missing themes are imported through import_catppuccin_macchiato and import_catppuccin_latte.
Generated theme IDs and the imported registry stay local. Already imported files are skipped.
If Rex is stopped, launch it and run dot update --only rex again, or use the palette import actions.
Existing app preferences are backed up in the local dot backup directory.
Relaunch Rex to apply font, sidebar, and appearance preferences.

## Set up SSH and agent integration

The rex step in dot init and dot update offers rex terminfo setup.
It installs xterm-rex under ~/.terminfo, writes ~/.config/rex/ssh_config,
and adds an Include line to ~/.ssh/config.
The guard uses xterm-256color for hosts without xterm-rex. Generated files stay local.
Use rex terminfo remove to undo setup.

If the skill or hook is missing or outdated, the same step offers rex skill setup.
This writes the shared skill stub and ~/.claude/settings.json, which are tracked.
Review the diff before committing. Doctor warns, rather than fails, for missing setup.

The rex step also adds disable-model-invocation: true to the skill stub's front matter.
Agents then load the Rex skill only when asked, for example with /skill:rex.
In Pi, agents drive Rex through codemode tools instead: the rex namespace (rex_* tools) from
Dillon Mulroy's [rex-sdk](https://github.com/dmmulroy/rex-sdk) Pi package, declared in Pi's settings.json.
It speaks Rex API revision 18. If a Rex update drops that revision, the tools fail until rex-sdk catches up.
Pi installs it from the [luxass/rex-sdk](https://github.com/luxass/rex-sdk) fork for now. Upstream's
first rex_* call fails under Pi's module loader with "Cannot read properties of undefined (reading
'RexToolRuntime')"; the fork's main adds one commit that imports the SDK half once. When upstream main
has that fix, point settings.shared.json back at git:github.com/dmmulroy/rex-sdk.
Rex reports the edited stub as outdated, so doctor asks Rex about a copy without
that line in a temporary HOME. After rex skill setup rewrites the stub, the step adds
the line again.

## Transfer a Pi session to another host

This is Dillon Mulroy's transfer, adapted to the local config path:
[transfer_pi_session/](../../../stow/rex/.config/rex/transfer_pi_session/README.md) for Rex,
and [rex-transfer.ts](../../../stow/pi/.pi/agent/extensions/rex-transfer.ts) for Pi.
See [CREDITS.md](../../../stow/rex/.config/rex/CREDITS.md).

Run it from the Rex palette (Transfer pi Session to Host…) or with /transfer HOST in Pi.
It moves the Pi session in the pane, with its working tree, to another Rex host.
The host needs an ssh:// endpoint that connects without a prompt, and pi installed.
`init.lua` loads it with `require("transfer_pi_session")`.
After editing it, run its tests (no host is contacted):

```fish
rex do ~/.config/rex/transfer_pi_session/tests/run.lua
```

## Change shortcuts

See the [Rex keymap](../../../stow/rex/.config/rex/keymap/bindings.lua).
The prefix is Ctrl+B. It does not need a shifted key on a Danish keyboard.
After the prefix, / splits right and Enter splits down.
Prefix+x closes the focused pane. If it is the last pane, it closes the tab.
Prefix+u reopens the last pane, tab, or session you closed within Rex's undo period.
Prefix+v opens Find. There is no shortcut to close the app window.

Ctrl+H/J/K/L move focus between panes without the prefix. Rex passes the key to
Vim or Neovim when it is in front. Rex also passes the key to the terminal when
there is no pane in that direction. The dotfiles do not configure the editor side.
Theme import stays in the palette. There is no Twitch chat action.

After Lua edits, run:

```fish
rex config check
rex config reload
```

Rex does not watch the file. Fish adds the bundled CLI to PATH and prefers
the running server's CLI inside Rex without moving shared system directories
ahead of user tools.
