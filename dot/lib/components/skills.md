# Shared Agent Skills

Dot stow links [config.yaml](../../../stow/skills/.config/skills/config.yaml) to
`~/.config/skills/config.yaml`. Skills 1.11.0 or later uses global scope and copies skills
for Universal by default. It records imports in the lock, rejects duplicate names in a source,
and runs audits without telemetry. Git only initializes submodules on the source host.

Run these commands from the dotfiles checkout to avoid overrides from another project's
`skills.config.yaml`. `skills config` shows each setting and its source.

```fish
sfw pnpx skills config
sfw pnpx skills config validate
sfw pnpx skills list
sfw pnpx skills add SOURCE --skill NAME
sfw pnpx skills update
sfw pnpx skills remove NAME
```

If the CLI predates 1.11.0 or the configuration is missing, use `-g` for all four skill commands.
For imports, use `sfw pnpx skills add SOURCE -g --skill NAME -a universal --copy`.

To use 1.11.0 during the five-day wait, exempt only that version for one command.
The age rule still applies to dependencies. Replace `config validate` with the command you need.

```fish
sfw pnpm --config.minimum-release-age-exclude=skills@1.11.0 dlx skills@1.11.0 config validate
```

Global operations change tracked files in [shared/agents/](../../../shared/agents/).
Review the diff. Commit or stash local edits before updates because the CLI can overwrite them.
Keep credentials, private sources, and machine-local paths out of the native lock.

## Update third-party skills

Dot update fetches updates for the skills in the lock into a temporary folder. It shows
the skills.sh audit warnings and the skills that changed, then asks before it applies them.
Agents use the files immediately, so read the warnings first. `--yes` applies them without asking.

```fish
dot update --only skills
git diff -- shared/agents
```

Dot skips the update when a third-party skill or the lock has uncommitted changes.
It never updates Cua Driver, which has local edits, or skills that are not in the lock.
Review and commit the result yourself.

## Check ages

`dot skills-check` lists how long ago each skill was updated, oldest first.
It needs [Blood](blood.md) and Clang, and builds
[skill-lock-report](../../../tools/skill-lock-report/README.md) on first use.
It does not check upstream for new versions.

## Links and scope

Dot init --only skills creates these links without clearing lock entries:

```text
~/.agents/skills                       -> shared/agents/skills/
~/.claude/skills                       -> ~/.agents/skills/
~/.agents/.skill-lock.json             -> shared/agents/.skill-lock.json
```

The skills/.skill-lock.json path under XDG_STATE_HOME points to the same tracked lock.
The default state root is ~/.local/state. Dot stow does not touch these links.
Dot unstow removes them.

For a project install, run `sfw pnpx skills add SOURCE --skill NAME --project` from the project root.
Add `--symlink` to override copy mode. By default, `add` and `sync` leave `.gitignore` unchanged.
Use `--gitignore` for one command or set `gitignore: always` in the project's `skills.config.yaml`.
Do not run project commands from HOME.
They can reach the shared skill directory with a different lock.
The CLI can also change agent-specific links. Inspect them after updates.

## Maintain local adaptations

Edit only locally maintained skills. Before adapting an imported skill, remove its lock
entry without deleting its files. The native remove command deletes files too.
No separate local inventory is needed. Record upstream SHAs in update commits when known.

Cua Driver is the exception: keep its native lock entry. Local changes are limited to
LOCAL.md and the read-first note in SKILL.md. Restore both after upstream updates.
See [Cua Driver](cua.md).
