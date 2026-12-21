# Local desktop fonts

Put licensed desktop font files in `~/.local/share/dot/fonts/`. If you set `XDG_DATA_HOME`, use its `dot/fonts/` directory instead.
Put the `.otf` or `.ttf` files directly in that directory, not in subfolders.
Keep the files outside the public dotfiles. Keep trial fonts local.

If the source folder does not exist, dot offers to clone [luxass/fonts](https://github.com/luxass/fonts) over SSH.
The repository is private. Your GitHub SSH key needs access to it.
Dot only installs the four prebuilt Relay Mono faces from `dist/`. It does not build fonts.
If any of the four faces is missing, restore the prebuilt files in the local checkout and rerun the install.

```fish
dot init --only fonts
dot update --only fonts
dot doctor --only fonts
```

`dot update` runs `git pull --ff-only` in the checkout first. If the checkout has local changes or the pull fails, dot prints a warning and installs the files that are already there.

Dot uses `~/Library/Fonts/` on macOS and `${XDG_DATA_HOME:-$HOME/.local/share}/fonts/` on Linux. On Linux, dot refreshes `fc-cache` after changes when available.
If an installed Relay Mono face is different from the face in `dist/`, dot moves the old file to its backup folder and installs the new one. You do not need to remove the old faces in Font Book. Relaunch Rex and other apps that use Relay Mono to load the new faces.
Dot never replaces other fonts that already exist in `~/Library/Fonts/`.
`dot doctor` reports a Relay Mono face that is different from `dist/` as outdated.
If there is no checkout and you have not supplied local fonts, dot skips the install.
On macOS, after you install Relay Mono, run `dot update --only rex` to apply the [Rex preferences](../../../stow/rex/.config/rex/macos-defaults.conf).
Relaunch Rex after changing its font preference.
