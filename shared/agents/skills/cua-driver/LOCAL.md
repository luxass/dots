# Cua Driver: local integration

Read this with the upstream `SKILL.md`. These are local integration rules, not
a replacement for the upstream guides or the installed tool schemas.

## Native Pi MCP

Use the persistent `computer` server in `~/.pi/agent/mcp.json`. It runs
`cua-driver mcp` through Pi's native MCP support. No adapter extension,
permission flags, or permission environment override is needed.

Tools have the `mcp__computer__` prefix and use `codemode` exposure. Discover
with `await searchTools("get_window_state", { namespace: "computer" })` and
inspect an unfamiliar tool with `await describeTool(name)`. Call it through
`tools`. Forward returned image blocks with `image(block)` to inspect them.
Do not print image base64 as text.

Keep the same MCP connection and session for a workflow. Use the CLI for
installation and diagnostics, not one-shot actions mixed into that workflow.
Read the upstream companion guides when needed. The installed schemas take
precedence when an example disagrees with the running driver.

## Use the GUI only when needed

If an API, a CLI tool, or a file operation can do the task, use it. Use Cua
for work that only exists in a GUI: native apps, signed-in app windows,
browser windows, and checking a result visually.

## Chrome profiles

The user has two Chrome profiles. Choose one before you act in Chrome:

- **Work:** work accounts, company services, and internal tools.
- **Personal:** personal accounts, finance, and shopping.
- If the task could belong to either, ask which profile to use.

Before the first action, read the window and confirm that it shows the chosen
profile or its signed-in account. Prefer a window that already uses the right
profile. Never switch profiles or sign in or out without a request.

## Browser and desktop

Do not attach Cua's browser tools to personal browser profiles or enable
remote debugging for them. Native app and window control remains available.
Use a driver-owned browser only when the user asks for one. Never substitute
one silently, and never copy a personal profile.

For page content in the user's signed-in Chrome (reading, clicking, filling a
web page), use the `browse` skill and its MCP server instead. Cua stays the
route for Chrome's own interface outside the page: menus, the profile picker,
extension popups, and permission prompts.

Use background input and keep the agent cursor visible. Ask before you take
over the foreground or the desktop, unless the user already allowed it for
this workflow.

Use exact window IDs and fresh element tokens. Inspect the rendered result
before you retry text insertion or report success. To close a tab, find the
exact tab and its own Close control. Afterwards, check that only that tab is
gone. Do not assume a keyboard shortcut closed it.

Do not turn on recording or history unless the user asks.

## When Cua refuses

A refusal is an answer, not an obstacle. Stop and tell the user what was
refused. Never work around it:

- no AppleScript, global pointer or keyboard injection, or other automation tools;
- no remote debugging, new permissions, or broader profile access;
- no unrestricted runtime or changed permission mode.

## Permissions

OS permission dialogs belong to the user. This includes Cua Driver's own
Accessibility and Screen Recording prompts: never approve them yourself, even
though the upstream `SKILL.md` allows it when the owner authorizes it.

## Concurrent work

Session labels do not create independent MCP connections or isolate input.
Keep one controller per shared desktop. Do not borrow another session's
screenshot or reuse its handles. Cursor overlays demonstrate cursor feedback,
not independent parallel browser input. For an explicitly requested demo,
report connection count separately from successful actions and elapsed time.

## Ownership and updates

The upstream pack was imported with `sfw pnpx skills` from `trycua/cua`, tag
`cua-driver-rs-v0.71.1`, path `libs/cua-driver/rust/Skills/cua-driver`.
Its provenance stays in `~/.agents/.skill-lock.json`. Use the skills CLI for
imports and updates. Do not hand-edit the lock metadata.

The lock pins a release tag, so `skills update` stays on that tag. To move to a
newer release, run this from HOME with the new tag:

```fish
sfw pnpx skills add https://github.com/trycua/cua/tree/TAG/libs/cua-driver/rust/Skills/cua-driver -g --skill cua-driver -a universal --copy -y
```

Retain the upstream pack with two local additions: this `LOCAL.md` and the
read-first note in `SKILL.md`. Before a CLI update, commit or stash local
changes. After the update, review the diff and manually restore this file and
the note if overwritten. Review their guidance against the installed binary.
The CLI does not guarantee preservation of these additions.

Keep one shared copy under `~/.agents/skills/`, not a duplicate Pi skill.
