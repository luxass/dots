# Local fonts on macOS

Put licensed desktop font files in `~/.local/share/dot/fonts/`. If you set `XDG_DATA_HOME`, use its `dot/fonts/` directory instead.
Put the `.otf` or `.ttf` files directly in that directory, not in subfolders.
Keep the files outside the public dotfiles. Keep trial fonts local.

If the source folder does not exist, dot offers to clone [luxass/fonts](https://github.com/luxass/fonts) over SSH.
The repository is private. Your GitHub SSH key needs access to it.
Dot only installs the four prebuilt Relay Mono faces from `dist/`. It does not build fonts.
If any of the four faces is missing, restore the prebuilt files in the local checkout and rerun the install.
Dot does not pull changes into an existing source folder. Pull updates yourself before you run the install again.

```fish
dot init --only fonts
dot doctor --only fonts
```

Dot copies missing files to `~/Library/Fonts/` and leaves existing files alone.
If there is no checkout and you have not supplied local fonts, dot skips the install.
After you install Relay Mono, run `dot update --only rex` to apply the [Rex preferences](../../../stow/rex/.config/rex/macos-defaults.conf).
Relaunch Rex after changing its font preference.
