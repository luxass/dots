# macOS settings

[macos/defaults.conf](../../../macos/defaults.conf) lists macOS settings, such as the Dock,
key repeat, Finder, window tiling, and the menu bar clock. The `macos_defaults` component
applies them with `defaults write` on every Mac. It does nothing on Linux.

## What dot does

- Dot init and dot update read each setting and write only the ones that differ.
  `true` and `1`, or `2` and `2.0`, count as the same value.
- After a write, dot restarts only the apps that read the changed settings: Dock,
  Finder, ControlCenter (menu bar clock), WindowManager (tiling), or SystemUIServer
  (screenshots). Keyboard and appearance settings apply after you log out and back in.
- If a value does not change after the write, a configuration profile manages it, as
  on a work Mac. Dot warns and continues.
- A malformed line stops the component before it writes anything.
- Dot doctor lists every setting that differs and changes nothing.

## Add or change a setting

1. Run `defaults read DOMAIN` before and after you change the setting in System Settings.
   The key that changed is the one to add.
2. Run `defaults read-type DOMAIN KEY` to find its type.
3. Add a line to macos/defaults.conf: `DOMAIN  KEY  TYPE  VALUE`. TYPE is `bool`, `int`,
   `float`, or `string`. A string value can contain spaces.
4. Run `dot update --only macos_defaults`.

To stop managing a setting, delete its line. Dot never resets a setting to the macOS default,
so the current value stays until you change it.
