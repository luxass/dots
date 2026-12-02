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

Pi discovers linked extensions at startup. Do not commit local development package paths
in settings.json. Re-add them on each machine with pi install.
Dot hooks configures a Git clean filter that removes lastChangelogVersion from staged
settings content. Pi can keep writing the key locally. Doctor warns if the filter is missing.
For native computer use, see [Cua Driver](cua.md).

## Check Pi extensions

Dot lint checks the Pi extensions. Standalone extensions (a single file with
tests) run with Node's test runner. Packaged extensions (a folder with its own
package.json, such as mpl and session-finder) run their workspace `check`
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

/find searches the current session, every branch. /find-all searches every session on this Mac.
It is [Dillon Mulroy's session-finder](../../../stow/pi/.pi/agent/extensions/session-finder/README.md),
copied with credit. Its index is ~/.pi/agent/cache/session-finder/index.sqlite, outside the repository.
The index is safe to delete; it rebuilds.

## Review with Plannotator

Pi declares its review package in [settings.json](../../../stow/pi/.pi/agent/settings.json).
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
