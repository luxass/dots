# git-browse

`/gitbrowse` opens the current Git repository, a file, or a commit on its forge
(GitHub, GitLab, Bitbucket, SourceHut, Gitea, Forgejo) in the web browser.

## Usage

| Command | Opens |
|---|---|
| `/gitbrowse` | The current branch's tree page |
| `/gitbrowse repo` | The repository home page |
| `/gitbrowse src/app.ts` | A tracked file |
| `/gitbrowse src/app.ts:42` | The file with line 42 highlighted |
| `/gitbrowse src/app.ts:10-20` | The file with lines 10 to 20 highlighted (`20-10` works too) |
| `/gitbrowse src/` | A tracked directory |
| `/gitbrowse a1b2c3d`, `HEAD~2`, `v1.0` | A commit page |

Paths are relative to pi's working directory, like in a shell. Quote a path
that contains spaces. Tab completes `repo` and tracked paths, one directory
level at a time.

If a tracked path and a revision have the same name, the path wins. To open a
file named `repo`, type `./repo`.

## Behavior

**Remote.** The branch's push remote, then its upstream remote, then `origin`,
then the only remote. Remotes without a web URL (local paths, `file://`) are
skipped. If several remain and none matches, pi asks which one to use.

**Remote URL.** HTTPS, HTTP, `ssh://`, `git+ssh://`, `git://`, and
`user@host:owner/repo` remotes work. Credentials are dropped. SSH and `git://`
remotes open over HTTPS. If an SSH host has no dot, such as `github-work`,
`ssh -G` finds the real host name in your SSH config. Azure DevOps SSH remotes
map to `https://dev.azure.com/<org>/<project>/_git/<repo>`.

**Refs the remote does not have.** These checks use the remote-tracking refs
from your last fetch. They make no network calls.

- No argument, and the branch is not on the remote: the repository home page.
- A path, and the branch is not on the remote: the remote's default branch
  (`refs/remotes/<remote>/HEAD`), else `HEAD`.
- A commit that no branch of the remote contains: the commit page anyway, with
  a warning that it may not exist yet.
- Detached HEAD: the commit SHA instead of a branch name.

The notification shows every fallback next to the URL.

**Opening.** On macOS `open` opens the URL, on Linux `xdg-open`. In an SSH or
mosh session, or when the opener fails, the URL goes to the clipboard through
pi's clipboard helper. That helper uses OSC 52 in remote sessions, so the copy
reaches your local terminal. If copying fails too, the notification still shows
the URL.

**Safety.** Git and SSH run through pi's exec API with an argument array and a
timeout, never through a shell. Paths go to Git after `--`. Revisions that
start with `-` are refused, and SSH aliases must be plain host names.

## Add a forge

Add one entry to `FORGES` in [forges.ts](forges.ts): a name, a host test, and
the five URL shapes (tree, file with line anchor, directory, commit). Builders
receive unencoded refs and paths and return the part after the repository home
URL. Use `refSegment` and `encodePathSegments` so `/` in branch names stays
readable. Earlier entries win, so put specific hosts before broad matches. Add
a case to `test/forges.test.ts`.

A host with no matching entry opens the repository home page, with a note that
says why.

## Layout

```
index.ts            registers /gitbrowse; wires pi.exec, the UI, and the clipboard
browse-argument.ts  parses the argument: repo, path:N-M, path or revision
browse-plan.ts      resolves the target, picks the remote, applies fallbacks, builds the URL
git-repository.ts   read-only Git queries (paths, revisions, remote-tracking refs)
remote-choice.ts    remote priority order
remote-url.ts       remote URL to web URL
ssh-host.ts         SSH config alias lookup (ssh -G)
forges.ts           forge table and URL builders
deliver-url.ts      open in the browser, or copy to the clipboard
notification.ts     the message pi shows
path-completion.ts  tab completion with a short-lived cache
command-runner.ts   seam over pi.exec, faked in tests
errors.ts           GitBrowseError for expected failures
```

## Check

From `stow/pi/.pi`:

```fish
pnpm --filter pi-git-browse-extension run check
```

The tests use fake command runners and temporary Git repositories. They never
open a browser or touch the network.
