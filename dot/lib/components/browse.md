# browse

[browse](https://github.com/anomalyco/browse) lets agents use your signed-in Chrome.
It has two parts: a small program (`browse`) and a Chrome extension. The agent talks to
the program over MCP (Model Context Protocol). The program talks to the extension.
Agents work in their own tab groups. They hand a tab to you for logins, 2FA, and payments.

## What dot does

- Dot init installs `browse` into ~/.local/bin when it is missing. It downloads the
  official installer to a file first, then runs it with `--no-setup`. That option
  installs only the program. It does not change agent configuration files.
- Dot update does the same. browse updates itself every hour, so dot never replaces it.
- Dot doctor checks the program and warns until a browser is paired.
- Pi's MCP entry is the `browse` server under `mcpServers` in
  [mcp.shared.json](../../../stow/pi/.pi/agent/mcp.shared.json). Dot adds it to
  ~/.pi/agent/mcp.json on macOS and on Linux with browse installed. Its tools use the `mcp__browse__` prefix through codemode.

The same installer supports macOS and Linux. Dot ignores Ubuntu's unrelated system command named `browse`.

## Pair Chrome once

Dot init offers to pair Chrome and waits for it. To do it later, run this in a terminal:

```fish
browse install --agent none --no-modify-path
```

The command opens the Chrome Web Store when Chrome does not have the extension yet.
Add the extension, and pairing finishes by itself. `--agent none` keeps browse from
editing agent configuration. `--no-modify-path` keeps it from editing shell files.

For another Chrome profile, run `browse pair` and enter the code on the extension's
options page. `browse pair --list` lists paired browsers. `browse pair --revoke NAME`
removes one. Restart Pi after the first pairing so it loads the server.

## Local state

browse keeps its token, logs, and settings under ~/.local/share/browse. Never track them.
`browse status` shows the relay, the paired browsers, and update checks.

## Remove browse

Run `browse uninstall`, then remove the extension from Chrome. Remove the `browse`
entry from mcp.shared.json and the component from `DOT_COMPONENT_ORDER` if you stop
using it. The next dot update removes the server from each Mac's mcp.json.
