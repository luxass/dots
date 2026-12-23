# skill-lock-report

Lists how long ago each skill in the [Skills lock](../../shared/agents/.skill-lock.json)
was updated, oldest first, and marks old ones as stale. It is written in Blood.

`dot skills-check` builds it when its source changes, then runs it on the tracked lock.
The binary goes to `~/.cache/dot/skill-lock-report`.

A skill's age comes from the lock's `updatedAt`. The tool does not contact upstream, so
"stale" means "not updated here for a while", not "a newer version exists".

To build it yourself, you need the [Blood toolchain](../../dot/lib/components/blood.md) and Clang 16 or later.
Run Blood from this directory, where it finds `package.blood`:

```fish
cd tools/skill-lock-report
blood build skill_lock_report.main -o ./skill-lock-report
./skill-lock-report
```

| Option | Effect |
| --- | --- |
| `--max-age DAYS` | Age at which a skill is stale (default 90) |
| `--stale` | List only stale skills |
| `--check` | Exit with status 1 when a skill is stale |
| `LOCK` | Lock file to read (default `~/.agents/.skill-lock.json`) |

Errors exit with status 2. Run the tests with `blood test`.
CI does not run them, because its runners do not have Blood.
