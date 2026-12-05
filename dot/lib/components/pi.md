# Pi

Public [Pi customizations](../../../stow/pi/.pi/agent/) are linked into ~/.pi/agent/.
Auth, trust, sessions, logs, caches, and downloaded packages stay outside the checkout.
Shared skills use the [shared collection](skills.md), not duplicate Pi copies.

## Update Pi

Dot init installs extension dependencies in `stow/pi/.pi` because Pi loads extensions
from their real path in the repository. To run only that step, use `dot init --only pi`.
Do not run a plain `pnpm install` there. It can skip the mpl build.

Dot compares the lockfile, workspace configuration, package manifests, and Node.js
and pnpm versions with the last verified install. The comparison also includes the
repository's pnpm policy file, if present. Dot skips the install only if these inputs
match and the required direct dependencies and mpl build output are still present.

Dot records the last verified install in `stow/pi/.pi/node_modules/.dot-install-fingerprint`.
Git and Stow ignore that folder. To force the install step, remove that file.
If the mpl build output is missing, Dot runs the normal install. If pnpm does not
restore the output, Dot reports the failure and does not record the install.

Dot update runs Pi's native self-updater, checks those dependencies, then offers
extension package updates. The two native updates use a one-command release-age
exception. The workspace install skips the age check only for the eight pinned Pi
packages at version `1.7.0`. All other workspace dependencies must meet the
five-day rule.
Managed global tools are declared in [paths.sh](../paths.sh).

Pi discovers linked extensions at startup.
For native computer use, see [Cua Driver](cua.md).

## Settings on each machine

Each machine has its own ~/.pi/agent/settings.json. It is a real file, not a link,
and Git does not track it. So `/model`, `deviceId`, and Pi's own writes stay on
that machine.

[settings.shared.json](../../../stow/pi/.pi/agent/settings.shared.json) holds what
every machine shares. Stow never links it. It has two parts:

- `settings`: keys such as `theme` and `defaultTools`. Dot init and dot update copy
  them into the local file. Shared values win. Objects merge, so a local key inside
  `notices` stays. Keys that are not listed, such as `defaultModel`, stay local.
- `packages`: Pi packages for every machine. Dot installs missing ones with
  `sfw pi install` and the same one-command release-age exception as package updates.

To stop using a package everywhere, remove it from `packages` and run dot update on
each machine. Dot removes only the packages it installed itself. It writes each
install to a local record in ~/.local/state/dot/pi-packages.json. A package you
installed by hand with `pi install` stays, even if the shared list named it for a
while. The first run removes nothing. A record written by an older dot lists every
shared package of that time; dot still treats those as its own.

Dot backs up the local file under the dot state directory's backups/ before it
changes it. Dot doctor shows the differences and planned installs and removals,
and changes nothing.

Pi rewrites settings.json while it runs. If Pi is open during dot update, it can
save an older copy when it exits. Close Pi before dot update, or run dot update
again when dot doctor reports a difference.

The first run on a machine replaces the old link into the repository with a copy.
The copy drops the shared `deviceId`; Pi creates a new one on first use. On a
machine that pulled before it ran dot update, the old link is gone. Dot then starts
from the shared settings, so pick a model again with `/model`.

## MCP servers on each machine

~/.pi/agent/mcp.json works the same way. It is a real file on each machine, and
[mcp.shared.json](../../../stow/pi/.pi/agent/mcp.shared.json) lists the shared servers:

- `mcpServers`: servers for every machine.
- `macosMcpServers`: servers only for macOS. Linux machines do not get them. Cua
  Driver (`computer`) and `browse` need macOS. `executor` is here because the Linux
  devboxes' egress firewall blocks mcp.executor.sh.

Dot init and dot update set each shared server in the local file. The shared entry
replaces the local one, except a local `"enabled": false`, so a server you turn off
in `/mcp` stays off. Servers you add by hand with `pi mcp add` stay. Dot removes
only servers it added that the shared file no longer lists. Its record is in
~/.local/state/dot/pi-mcp-servers.json. Login tokens stay in ~/.pi/agent/mcp-auth.json.

The first run turns the old link into a copy. All servers in that copy came from
the repository, so dot owns them, and a Linux machine drops the macOS-only ones.
Dot doctor shows differences and planned additions and removals.

## Check Pi extensions

Dot lint checks the Pi extensions. Standalone extensions (a single file with
tests) run with Node's test runner. Packaged extensions (a folder with its own
package.json, such as mpl and git-browse) run their workspace `check`
script: type checks and tests.

Packaged checks need their dependencies, so run `dot init --only pi` first.
Without them, dot lint warns and skips the packaged checks.

Do not run `pnpm --dir stow/pi/.pi run check` by hand. Pnpm checks the lockfile
against the release-age policy first, and the pinned Pi release is newer than
the policy allows. Dot lint applies the same narrow exception as dot init.

## Draw charts

The codemode tool mpl_render draws matplotlib-style charts. It is
[Dillon Mulroy's extension](../../../stow/pi/.pi/agent/extensions/mpl/README.md), copied with credit.
Charts follow Pi's light or dark theme (Catppuccin Latte or Macchiato).
Files go to ~/.pi/agent/work/charts/<date>/, outside the repository.
Dot doctor checks that the mpl library is built.

## Search sessions

The [@luxass/pi-session-search package](https://www.npmjs.com/package/@luxass/pi-session-search)
adds two commands. /find searches the current session, including every branch.
/find-all searches every Pi session on this machine.
Run `dot init --only stow,pi` to remove the old extension links and install the package. Then restart Pi.

Type to filter the results. Every word must appear. Press Enter to open a match.
Pi asks before it switches to another branch or session.
The package README lists the keys and the query syntax.

/find-all uses an index in ~/.pi/agent/cache/session-search/, outside the repository.
Pi updates it in the background shortly after it starts and when you open /find-all.
The index is safe to delete. Pi rebuilds it.

## Mention skills anywhere in a prompt

The [@luxass/pi-personal package](https://www.npmjs.com/package/@luxass/pi-personal)
lets you write `/skill:name` anywhere in a prompt, not only at the start.
Type `/` in the middle of a prompt to get skill suggestions. Pi loads each mentioned skill once.
Run `dot init --only stow,pi` to remove the old extension link and `pi update --extensions` to get the new package version. Then restart Pi.

## Open the repository in the browser

/gitbrowse opens the current repository on its forge, such as GitHub or GitLab.
Give it a path to open a file or directory. Add `:N` or `:N-M` to highlight lines.
Give it a revision, such as a SHA or a tag, to open a commit. /gitbrowse repo opens the home page.
Over SSH or mosh, it copies the URL to the clipboard instead.
It never fetches. If the remote lacks your branch, it opens a fallback page and says why.
See the [git-browse README](../../../stow/pi/.pi/agent/extensions/git-browse/README.md).

## Manage Git worktrees

A Git worktree is a separate checkout of the same repository. In Pi's terminal UI,
run `/worktrees` from a Git repository to see its checkouts and their status.

- Select `Create worktree` to choose a branch, a folder name, and an optional base revision.
  Leave the folder name blank to use the same branch-derived name as Fish's `wt`.
  If the local branch exists, Pi reuses it. Otherwise, Pi uses the base you enter or Fish's default branch rules.
- Select `Create from GitHub issue` to suggest a branch name from an issue in `origin`.
  Select `Create from GitHub PR` to start from the pull request's head commit, including fork PRs.
  Both use the GitHub CLI. You can edit the suggested branch and folder before creation.
- Select `Fetch origin` to update and prune remote-tracking branches. Manual and issue creation do not fetch.
- Select a checkout and choose `Open Pi in a new Rex tab` to start a fresh Pi session there.
  This requires running Pi inside Rex. Your current tab and session stay open.
- To remove a checkout, select it and choose `Remove worktree`. Keep the local branch,
  or ask Git to delete it with `git branch -d`.
  Pi asks for final confirmation and never forces removal or branch deletion.

Like Fish's `wt`, Pi uses `WT_DIR` if it is not empty in Pi's environment. Otherwise, Pi uses
`<repo>.worktrees` beside a normal checkout or the folder that contains `.bare`.
The Pi session stays in its current directory. The Fish commands still work as before.

Pi will not remove the current or primary checkout, a locked or missing checkout,
or a checkout with changed, untracked, or ignored files. If a detached checkout has
commits that no branch or tag contains, save them on a branch or tag before removal.

The [standalone extension](../../../stow/pi/.pi/agent/extensions/pi-worktrees/) follows
[Dillon Mulroy's `/worktrees` design](https://github.com/dmmulroy/.dotfiles/tree/9dccb2d0dc067b666e4d97faa506fabc877529bf/home/.pi/agent/extensions/pi-worktrees).
It uses Pi's built-in dialogs and calls Git directly instead of using the upstream skill script.
To run only its tests, use this command from the repository root:

```fish
node --test stow/pi/.pi/agent/extensions/pi-worktrees/test/*.test.ts
```

## Review with Plannotator

Pi declares its review package in [settings.shared.json](../../../stow/pi/.pi/agent/settings.shared.json).
Starting Pi can download declared packages. Restart Pi after installation.

Use these host commands once installed:

- /plannotator-review opens code review.
- /plannotator-annotate <file.md> opens a document.
- /plannotator-last opens the last response.

In Pi, /plannotator-plan-mode toggles planning restrictions until approval.
Shared [review preferences](../../../stow/plannotator/.plannotator/config.json) select unified diffs,
wrapped lines, hidden whitespace changes, and focused feedback.
Reviews and credentials remain local and outside Git and Stow.
Reviews open in the browser. No extra command files are needed.

## Appearance

Pi follows its host terminal with Catppuccin Macchiato in dark mode and Latte in light mode.
Restart Pi to load the theme pair. Rex follows macOS appearance.
