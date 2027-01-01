# Cua Driver

Pi declares Cua Driver through native MCP as the `computer` server under `mcpServers`
in [mcp.shared.json](../../../stow/pi/.pi/agent/mcp.shared.json). Dot adds it to ~/.pi/agent/mcp.json on macOS and on Linux with the driver installed.
It runs cua-driver mcp with standard permissions, without startup grants or approval bypasses.
No adapter extension, Cua Spaces, or VM is required.

## Linux

The [vendor installer](https://cua.ai/driver/install.sh) installs the driver in
`~/.local/bin`. Dot disables automatic agent connection, GUI tests and PATH edits.
Run `cua-driver doctor` in your local graphical session to inspect X11, XWayland
or native Wayland access. A running daemon does not guarantee screen capture or input.
Dot never opens permission dialogs over SSH.

## Set up macOS permissions

Dot init installs Cua Driver through the [official installer](https://cua.ai/docs/cua-driver/quickstart).
The signed app goes in /Applications and the CLI in ~/.local/bin.
The installer does not edit shell startup files. You approve macOS permissions yourself.
Dot init offers the permission setup after installing when a permission is missing, or when
the daemon is stopped and dot cannot tell. If you skip it, run it later:

```fish
cua-driver permissions grant
cua-driver doctor
pi mcp list
```

In an existing Pi session, use /reload and inspect /mcp.
Use Cua for GUI work and ordinary tools for files and command-line work.
Ask before visible desktop takeover unless the task already authorizes it.

## Update safely

Dot update offers the native updater and preserves the selected release channel.
If the daemon is running, stopping it interrupts computer-use sessions.
Dot asks before stopping it and aborts if it does not stay stopped.
Reconnect Pi afterward. A changed signing identity can require permission grants again.
Dot update does not open the permission setup; run dot doctor --only cua to check.
The --yes option cannot approve macOS dialogs.

Doctor inspects the CLI, signature, daemon, and permissions without starting the daemon
or opening permission prompts. A stopped daemon produces a warning.
Dot stow only links configuration. It never installs or launches Cua.
The skills component links the skill.

The imported [skill pack](../../../shared/agents/skills/cua-driver/) keeps its native lock entry.
Restore LOCAL.md and the read-first note in SKILL.md after updates.
See [skills maintenance](skills.md).
