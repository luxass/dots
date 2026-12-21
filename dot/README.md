# dot

`dot` sets up, updates, and checks this Mac, Ubuntu, or Arch Linux machine from the repository.
It is Bash, split into small files. It runs on the macOS system Bash (3.2) and on
Linux Bash, and needs no managed language runtime. platform.sh detects the OS,
and each component names the OS it runs on (`define_component NAME required|optional
"Title" [all|darwin|linux]`).

```fish
dot init                    # install everything (new machine)
dot update                  # pull the repository, then update everything
dot doctor                  # check everything; exits 1 on critical problems
dot doctor --strict         # also exit 1 when an optional component's check fails
dot components              # what dot manages, in run order
dot update --only rex,pi    # init, update, or doctor for some components
dot init --dry-run          # print the plan, change nothing
```

`dot help` lists every command. `dot <command> --help` shows its options.
The global `-v` (verbose) and `-y` (answer yes) flags work before or after any command.

## How it works

Everything `dot` sets up is a component: one file in
`lib/components/<name>.sh` or `platforms/macos/<name>.sh` with up to three steps.

| Step | Run by | Rule |
| --- | --- | --- |
| `component_<name>_install` | `dot init` | Required. Must be safe to run again: skip what is already there. |
| `component_<name>_update` | `dot update` | Optional. When it is missing, update runs install. |
| `component_<name>_check` | `dot doctor` | Required. Prints ✓, ⚠, or ✗ lines. Returns 1 only for real problems. |

`init`, `update`, and `doctor` walk the same ordered list
(`DOT_COMPONENT_ORDER` in `lib/component-registry.sh`). A tool cannot be
installed by `init` and then forgotten by `update` or `doctor`.

```text
dot init     -> for each component: install   (stop at a failed required one)
dot update   -> git pull (restart if dot/ changed) -> for each component: update
dot doctor   -> for each component: check     (exit 1 if a required one fails)
                then a summary table: ✓ ok, ⚠ warnings, ✗ failed
```

Each component is `required` or `optional`. A failed required step stops
`init` and `update`, and a failed required check fails `doctor`. Optional
components warn and continue. `dot components` shows the table.

`--only` and `--skip` take comma-separated component names. An unknown name or
a list without names is an error, so a typo never runs every component.

`dot_main` puts PNPM_HOME/bin, then ~/.local/bin, at the front of PATH before
any command runs (`lib/managed-path.sh`). Components rely on that order and do
not edit PATH themselves.

`init` and `update` take a run lock in the local dot state directory
(`~/.local/state/dot/run.lock`), so two runs never change the machine at the same time.
A lock left by a run that was killed is taken over by the next run. If dot says
another run holds the lock and none is active, remove that directory.

On Linux, `dot init --only onepassword` installs the [1Password CLI](lib/components/onepassword.md).
Prepare the base packages first. On Ubuntu, apt owns updates. For unattended
`--no-root` runs, install the CLI as root first. Setup never signs in.

## Platform ownership

Keep the command names and configuration shared. Install each tool with the
native package manager. [Platform detection](lib/platform.sh) reads the kernel
and Linux `ID` and `ID_LIKE`. A package family does not tell us whether the
machine has a desktop or whether the current session uses SSH.

```mermaid
flowchart TD
  CLI[init / update / doctor] --> Registry[One ordered component registry]
  Registry --> Shared[Shared components and Stow configuration]
  Registry --> Mac[macOS-only components]
  Shared --> Native[Explicit native implementations]
  Native --> Mac
  Native --> Linux[Linux: Rex and credential helper]
  Linux --> Apt[Ubuntu and Debian: apt]
  Linux --> Pacman[Arch and EndeavourOS: pacman]
```

| To change | Start here |
| --- | --- |
| Which components run | [Registry](lib/component-registry.sh): `DOT_COMPONENT_ORDER` and `load_components` |
| Which packages to install | [Native lists](../packages/) and [list editing](lib/package-lists.sh) |
| Which installed packages to upgrade | [Shared transaction selection](lib/package-manager.sh) |
| Native commands and upgrade rules | [Homebrew](platforms/macos/packages.sh), [apt](platforms/linux/apt/packages.sh), [pacman](platforms/linux/pacman/packages.sh) |
| Tools absent from Linux lists | [Linux extras](lib/components/linux_extras.sh), [apt installers](platforms/linux/apt/tools.sh), [credential helper](platforms/linux/git-credential-helper.sh) |
| 1Password installation | [Linux component](lib/components/onepassword.sh), [apt repository](platforms/linux/apt/onepassword.sh), [Arch builds](platforms/linux/pacman/onepassword.sh) |

Use the native list when a package needs no extra work. Keep short differences
in shared components. Put substantial platform code under `platforms/` and
source it explicitly. Loading a module must not change the machine. Tests
select a simulated platform after the CLI loads.

## Layout

```text
dot/
├── bin/dot                    # entry point: finds the repository, loads lib/, runs dot_main
├── lib/
│   ├── dot-lib.sh             # loads everything below in order
│   ├── dot-main.sh            # global options, command list, dispatch
│   ├── paths.sh               # repository paths and managed versions
│   ├── platform.sh            # DOT_OS, DOT_PACKAGE_MANAGER, run_as_root
│   ├── managed-path.sh        # PATH order shared with Fish: PNPM_HOME/bin, ~/.local/bin
│   ├── terminal-output.sh     # print_*, confirm, no_args, unknown_option
│   ├── file-links.sh          # backup_path, ensure_link, check_link, write_file_atomically
│   ├── dotfiles-repo.sh       # repo_git
│   ├── secret-scan.sh         # secret_scan_findings, report_secret_scan
│   ├── run-lock.sh            # acquire_run_lock, release_run_lock
│   ├── package-lists.sh       # packages/bundle, bundle.work, apt, and pacman: read, add, remove
│   ├── package-manager.sh     # Homebrew, apt, and pacman install, upgrade, uninstall, list
│   ├── component-registry.sh  # define_component, DOT_COMPONENT_ORDER, --only/--skip
│   ├── component-runner.sh    # run_component_phase install|update|check, summary
│   ├── components/<name>.sh   # shared lifecycle and component references
│   ├── components/<name>-<part>.sh  # a part of a large component; <name>.sh sources it
│   └── *.bats                 # tests, next to the code they cover
├── platforms/macos/           # Homebrew, Mac components, and Rex
├── platforms/linux/           # Linux implementations shared by both families
│   ├── apt/                   # Ubuntu and Debian
│   └── pacman/                # Arch and EndeavourOS
├── tests/headless-common.bash # snapshot and interactive Fish checks
├── commands/<command>.sh      # cmd_<command> and cmd_<command>_usage (dashes become _)
├── tests/test-helpers.bash    # shared bats setup: a temporary HOME, use_platform_for_test
├── tests/headless-ubuntu      # full init, update, and doctor --strict in an Ubuntu container
└── tests/headless-arch        # the same in an Arch Linux container
```

Sourcing `dot/bin/dot` defines every function and runs nothing. The bats tests use that.

A component's steps are named `component_<name>_install`, `_update`, and `_check`,
with no second name for the same step. Its helpers start with the component's name
(`rex_...`, `pi_...`). Examples include Pi
(`pi.sh`, `pi-settings.sh`, `pi-mcp.sh`) and Rex (`rex.sh`, `platforms/macos/rex.sh`,
`platforms/linux/rex.sh`).

Three rules keep failures from damaging files:

- Replace a file with `write_file_atomically TARGET COMMAND...`. The command writes
  to a temporary file, and a failed command or rename leaves TARGET unchanged.
- A loop that runs a package manager or another installer reads its list on file
  descriptor 3 (`read -u 3 ... done 3<<<"$list"`). An installer that reads stdin
  then cannot swallow the rest of the list.
- Never pipe into `grep -q` or return early from a loop that reads a pipe. The
  writer then fails under `pipefail`. Capture the output first.

## Add a component

1. Create `lib/components/<name>.sh`:

   ```bash
   # shellcheck shell=bash
   # Zoxide: what it is and anything surprising about how it is installed.
   define_component zoxide optional "zoxide"

   component_zoxide_install() {
     if command_exists zoxide; then
       print_success "zoxide is installed"
       return 0
     fi
     brew_without_cleanup install --formula zoxide
   }

   component_zoxide_check() {
     if command_exists zoxide; then
       print_success "zoxide"
     else
       print_warning "zoxide is missing; run 'dot init --only zoxide'"
     fi
   }
   ```

2. Add `zoxide` to `DOT_COMPONENT_ORDER` in `lib/component-registry.sh`, after
   whatever it needs.
3. Run `dot lint`. The registry tests fail when a component file is not in the
   order list or a step is missing.

A plain Homebrew, apt, or pacman package is not a component: run `dot package add <name>`.

## Add a command

Create `commands/<command>.sh` with `cmd_<command>` and `cmd_<command>_usage`.
Add a line to `DOT_COMMAND_SUMMARIES` in `lib/dot-main.sh`. Help and Fish
completions use this list. For command-specific options, edit
`stow/fish/.config/fish/completions/dot.fish`. The CLI tests fail when a
listed command has no `--help`.

## Tests

`dot lint` runs shellcheck, shfmt, and every `*.bats` file at the versions
pinned in `.mise.toml`. The bats tests run on `/bin/bash`, which is Bash 3.2 on
macOS, even when a newer Bash is first on PATH. Test files run several at a
time, each in its own bats process, so a test must not depend on another
file's state. To run one file with bats' full report:
`PATH="/bin:$PATH" mise exec -- bats dot/lib/run-lock.bats`.
Then dot lint parses the tracked Fish files and runs the Pi extension checks (see
[Pi](lib/components/pi.md#check-pi-extensions)). The pre-push hook and CI run it. CI also links the
stow and skills components into an empty HOME, checks them, and unlinks them.

Each test file loads `tests/test-helpers.bash`, which points HOME and every XDG
directory at a temporary directory. Tests replace commands such as `brew`,
`curl`, and `defaults` with shell functions or small scripts that record their
calls. A test that needs Git builds a throwaway repository and calls
`unset_git_repository_environment` first, because the pre-push hook runs the
tests with Git's hook variables set.

bats fails a test when a command fails, and three forms never do that reliably:

| Do not write | Because | Write |
| --- | --- | --- |
| `! command` | A negated command never fails a test. | `assert_fails command` |
| `[[ "$output" == *"text"* ]]` | On Bash 3.2 it fails a test only as the last command. | `[[ ... ]] \|\| false`, or `output_has "text"` and `output_lacks "text"` |
| `[ -d a ] && [ ! -L a ]` | A false first half never fails a test. | One assertion on each line |

`tests/test-helpers.bats` scans every test file for the last two forms.

When you fix a bug, add the test that would have caught it. For code that
writes files or installs things, test the failure too: what must stay unchanged
when a write, a download, or an install fails. A path that code reads at a
fixed place, such as `/Applications/CuaDriver.app`, takes a `DOT_*` override
(`DOT_CUA_DRIVER_APP`, `DOT_GH_EXTENSIONS_FILE`, `DOT_PACKAGES_DIR`) so that a
test can point it at a temporary directory.

`tests/headless-ubuntu` runs a full `dot init`, `dot update`, and
`dot doctor --strict` in an Ubuntu 26.04 container. It sends the container a tar
archive of the tracked and unignored files and mounts nothing, so ignored
files and `.git` never enter the container. Run it after Linux setup changes.
`tests/headless-arch` runs the same steps in an `archlinux:latest` container
with the same snapshot. Arch publishes x86_64 images only, so on another
host, such as an arm64 Mac, Docker emulates it. pacman's download sandbox
cannot work under emulation, so only then does the container turn it off.
On a native x86_64 host, as in CI, the sandbox stays on. CI runs both on
pushes to main. Run it after Arch or pacman changes.
