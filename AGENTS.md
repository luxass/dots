# DOTFILES

Personal macOS, Ubuntu 26.04, and Arch Linux (EndeavourOS) development environment managed with GNU Stow and the `dot` CLI.
This repo is public-facing. [README.md](README.md) is the entry point.
[dot/README.md](dot/README.md) explains the CLI. Operational references live beside
component scripts under `dot/lib/components/` and `dot/platforms/`.

## WHERE TO LOOK

| Task | Source | Reference |
| --- | --- | --- |
| Setup, update, and doctor flow | `dot/commands/{init,update,doctor}.sh`, `dot/lib/component-runner.sh` | [dot](dot/README.md) |
| Component order and selection | `dot/lib/component-registry.sh` | [dot](dot/README.md) |
| Packages | `dot/lib/components/packages.sh`, `dot/lib/package-*.sh`, `dot/commands/package.sh`, `packages/bundle*`, `packages/apt`, `packages/pacman`, `dot/lib/components/linux_extras.sh` | [Packages](dot/lib/components/packages.md) |
| Tools, apps, and fonts Arch does not package | `dot/lib/components/arch_apps.sh`, `dot/platforms/linux/pacman/*releases.sh` | [Arch apps](dot/lib/components/arch_apps.md) |
| 1Password (Linux install, app preferences) | `dot/lib/components/onepassword.sh`, `dot/commands/build-packages.sh`, `packages/pkgbuild/` | [1Password](dot/lib/components/onepassword.md) |
| Platform detection and native implementations | `dot/lib/platform.sh`, `dot/platforms/{macos,linux}/`, `dot/platforms/linux/{apt,pacman}/` | [Platform ownership](dot/README.md#platform-ownership) |
| Paths and versions | `dot/lib/paths.sh` | |
| Managed links | `dot/lib/components/stow.sh`, `dot/lib/file-links.sh` | [Stow](dot/lib/components/stow.md) |
| Runtime policy and global tools | `dot/lib/components/pnpm.sh`, `stow/runtime-policy/` | [pnpm](dot/lib/components/pnpm.md) |
| Public Git configuration | `stow/git/.config/git/config`, `dot/lib/components/git.sh` | [Git](dot/lib/components/git.md) |
| Secret scan | `dot/lib/secret-scan.sh`, `.secret-scan-allowlist` | |
| GitHub CLI | `stow/gh/.config/gh/`, `dot/lib/components/gh.sh` | [gh](dot/lib/components/gh.md) |
| Shell and prompt | `stow/fish/`, `stow/starship/` | [Fish](dot/lib/components/fish.md) |
| Rex configuration | `stow/rex/.config/rex/`, `dot/lib/components/rex.sh`, `dot/platforms/{macos,linux}/rex.sh` | [Rex](dot/lib/components/rex.md) |
| Pi customizations and reviews | `stow/pi/.pi/agent/`, `stow/plannotator/`, `dot/lib/components/pi.sh`, `pi-settings.sh`, `pi-mcp.sh` | [Pi](dot/lib/components/pi.md) |
| Cua Driver | `dot/lib/components/cua.sh`, `dot/platforms/{macos,linux}/cua.sh` | [Cua](dot/lib/components/cua.md) |
| browse (agent access to Chrome) | `dot/lib/components/browse.sh`, `shared/agents/skills/browse/` | [browse](dot/lib/components/browse.md) |
| Blood toolchain | `dot/lib/components/blood.sh` (Linux), `packages/bundle` (macOS), `shared/agents/skills/blood/` | [Blood](dot/lib/components/blood.md) |
| macOS settings (Dock, keyboard, Finder) | `macos/defaults.conf`, `dot/platforms/macos/macos_defaults.sh` | [macOS settings](dot/platforms/macos/macos_defaults.md) |
| Shared Agent Skills | `shared/agents/`, `dot/lib/components/skills.sh` | [Skills](dot/lib/components/skills.md) |
| Skill lock age report (Blood) | `dot/commands/skills-check.sh`, `tools/skill-lock-report/` | [skill-lock-report](tools/skill-lock-report/README.md) |
| Tests | `dot/**/*.bats`, `dot/tests/test-helpers.bash` | [dot](dot/README.md#tests) |

## CLI DESIGN

- `dot/bin/dot` loads `dot/lib/dot-lib.sh` and runs `dot_main`. Sourcing it only defines
  functions, which the bats tests use. `dot link` puts `~/.local/bin/dot` on PATH.
- Target macOS system Bash 3.2; the same code runs on Linux Bash. Do not use associative arrays, `mapfile`, `${x,,}`,
  `[[ -v ]]`, or globstar. Guard empty-array expansion under `set -u`.
  Assign arrays, then mark them `readonly NAME`: on Bash 3.2, `readonly NAME=(...)` inside a
  function makes a local array. Test with `/bin/bash`, not Homebrew's Bash; `dot lint` runs the
  bats tests that way.
  Runtime code must not require Node.js, Python, Ruby, or another managed language runtime.
  Exception: `dot skills-check` builds its report with Blood. Nothing else may depend on it.
- Shared components live in `dot/lib/components/`. Register macOS-only files from `dot/platforms/macos/` in `load_components`. Each file calls
  `define_component NAME required|optional "Title" [all|darwin|linux|pacman]` and defines `component_<name>_install`
  (safe to run again) and `component_<name>_check`. `component_<name>_update` is optional;
  without it, update runs install.
  A sign-in or permission that only a person can complete is a person step
  (`dot/lib/person-steps.sh`): a read-only `component_<name>_pending` and a
  `component_<name>_finish`, or `_finish_on_desktop` when it needs the local screen.
  `_pending` returns non-zero when it cannot tell, never "done". Install and update steps
  must not start a sign-in. List the name in `DOT_COMPONENT_ORDER` in
  `dot/lib/component-registry.sh`. Remove both to remove a component.
  Write each step in its `component_<name>_<step>` function; do not add a second name that only
  forwards to it. Split a large component into `<name>-<part>.sh` files that `<name>.sh` sources.
  A constant that one component uses lives in that component's file, not in `paths.sh`.
- Platform detection and root policy live in `dot/lib/platform.sh` (`DOT_OS`, `DOT_PACKAGE_MANAGER`, `is_macos`,
  `is_linux`, `run_as_root`, `sha256_digest`). Tag OS-only components instead of skipping inside
  them. Use `is_linux` branches inside a shared component only for small differences.
  Tests run as macOS by default; call `use_platform_for_test ubuntu` (or `arch`) for Linux paths.
- PATH order lives in `dot/lib/managed-path.sh` (`export_managed_paths`): PNPM_HOME/bin, then
  `~/.local/bin`. `dot_main` sets it once before every command; components must not put
  anything in front of it. Keep `conf.d/paths.fish` and `conf.d/pnpm.fish` in the same order. Use
  `DOT_CALLER_PATH` for checks about the user's own shell. Never delete tools dot did not install.
- Put useful operating instructions beside a component as `<name>.md`.
- init, update, and doctor walk `DOT_COMPONENT_ORDER`. A failed required step stops init and
  update, and a failed required check fails doctor. Optional components warn and continue
  (`dot doctor --strict` fails for them too). They share `parse_component_options`, which rejects
  an unknown component and a `--only` or `--skip` list without names.
  `dot stow` only re-links. Plugins, skills links, and app configuration belong to components.
- Add commands as `dot/commands/<name>.sh` with `cmd_<name>` and `cmd_<name>_usage`.
  `dot foo-bar` runs `cmd_foo_bar`. Add it to `DOT_COMMAND_SUMMARIES` in `dot/lib/dot-main.sh`
  for help and Fish command completion. Add command-specific options to `dot.fish` as needed.
  `dot_main` consumes the global `-v` and `-y` flags wherever they appear, so commands never
  parse them. Report an option a command does not take with `unknown_option`.
- Return status explicitly with `|| return 1`. Do not rely on `set -e` in functions:
  it is disabled for functions called from `if`, `&&`, or `||`.
- Use `x=$((x + 1))`, not `((x++))`, which fails under `set -e` at zero.
- Replace a file with `write_file_atomically` (or `pi_write_json_atomically` for JSON), so a
  failed write leaves the old file. A loop that runs an installer reads its list on file
  descriptor 3, so the installer cannot read the rest of the list from stdin. Do not pipe into
  `grep -q` or return early from a loop that reads a pipe: capture the output first, or the
  writer fails under `pipefail`.
- Use `print_*` helpers, `confirm`, and `pretty_path`. Warnings and errors go to stderr.
  Disable colors for non-terminal output and `NO_COLOR`.
- Use `ensure_link` and `check_link` for managed symlinks. Call `backup_path` before replacing anything.
- Put bats tests next to the code they cover as `*.bats`. Load `dot/tests/test-helpers.bash`.
  Tests use a temporary HOME and must never change the real machine. A bug fix comes with the
  test that would have caught it. For code that writes files or installs things, also test what
  stays unchanged when a step fails.
- In a test, end every `[[ ... ]]` assertion with `|| false` (or use `output_has` and
  `output_lacks`): on Bash 3.2 a failing `[[ ]]` fails a test only as its last command. Use
  `assert_fails` instead of `! command`, and never join assertions with `&&`.
  `dot/tests/test-helpers.bats` checks the test files for this.

## SAFETY AND LOCAL STATE

- Target macOS on Apple Silicon, x86_64 Ubuntu 26.04 (apt), and x86_64 Arch Linux
  (pacman; EndeavourOS and other `ID_LIKE=arch` systems). No GNOME or KDE preferences, WSL,
  or other distributions unless asked. Prefer the `dot` CLI, never bare Stow.
- Edit files under `stow/`, not symlink targets in HOME. Do not stage or commit unless asked.
- Never track or stow tokens, auth, private keys, private identities, histories, sessions,
  logs, caches, sockets, downloaded plugins, or machine-local secrets. Never print sensitive
  auth or local identity values while debugging or reporting diagnostics.
- Each `stow/<package>/` mirrors HOME. `dot-*` names become hidden files.
  `STOW_PACKAGES` deploys with `--dotfiles --no-folding`.
  Git ignores do not affect Stow. Keep runtime state physically outside packages.
  Shared Stow exclusions cover `node_modules`, `.DS_Store`, and private Git paths.
- Keep gh `hosts.yml` and Rex generated state local.
  Codex config stays local too:
  `stow/codex/` contains ignore policy only.
- Public Git defaults belong in `stow/git/.config/git/config`, which includes
  `~/.config/git/local.conf` last. Private profiles belong there and under `~/.config/git/extras/`.
  Keep work name, email, and signing key together. Keep private paths in Git and Stow ignores
  and out of `stow_sources`. Preserve signing behavior.
- Use Homebrew's CA bundle on macOS and the system bundle on Linux (`stow/git/.config/git/linux.conf`,
  linked as `~/.config/git/platform.conf` on Linux only). Never modify Apple's system bundle or
  disable TLS verification. Commit signing stays on for Linux too (ssh-keygen with a forwarded agent).
- Runtime policy holds install rules, never auth. Keep release-age overrides scoped to a command.
  Never relax the global policy. Use Socket Firewall for package-manager installs
  (`sfw pnpm install`, `sfw npm install`, etc.). Only standalone pnpm and sfw bootstraps are exempt.
- Use HOME, repo-relative paths, or existing helpers instead of hardcoded user paths.
  Do not create nested Git repositories or unmanaged dependency installs inside Stow packages.
- Do not reintroduce OpenCode, Herdr, tmux, Ghostty, skhd, lazygit, wezterm, Neovim configuration, or custom alias/function
  files unless requested. Do not add casks in `packages/bundle.work` or a Linux work list unless asked.

## FEATURE CONSTRAINTS

Read the relevant feature reference before changing its behavior. These constraints also apply:

- Homebrew: use `dot package add/remove` to change the Brewfiles. `packages/bundle` is the base
  list for every machine. `packages/bundle.work` holds work formulas only; casks belong in base.
  Init asks before installing the work list and saves nothing. Update upgrades every outdated
  package. Run Homebrew changes through `brew_without_cleanup`. Never add `brew cleanup`,
  automatic cleanup, or anything that deletes user data. Failed installs are recorded only in the
  local dot state directory.
- Linux installs, repository first: install from the system package manager or an official,
  signed vendor repository. Download an installer only when neither has the tool, and say why
  next to the code. Allowed exceptions: uv on Ubuntu (Astral has no apt repository), pnpm and
  node (pinned pnpm, the same as on macOS), Fisher on Ubuntu (apt has no package),
  git-credential-github-app (our own release, checksum-verified), Blood (its publisher installer
  verifies checksums), and the [Arch app sources](dot/lib/components/arch_apps.md).
  For Arch, use official Arch packages or signed vendor repos first.
  If neither has a suitable package, use only approved first-party Linux releases. Ask before
  using an unofficial package or substituting a different app.
- 1Password on apt: download the app and CLI through the signed vendor repository. See `dot/lib/components/onepassword.md`.
- 1Password on Arch: build with makepkg as the user, install with `pacman -U` as root. Build
  the app only from 1Password's own AUR package, after the maintainer and .SRCINFO checks;
  nothing from the AUR runs before they pass. Never use the AUR's third-party 1password-cli.
- Root: run root commands only through `run_as_root`. Before anything that runs sudo itself,
  such as a vendor installer, call `root_allowed`. `--no-root` (`DOT_NO_ROOT`) must hold:
  Ansible runs dot with it and never answers a sudo prompt.
- apt: `packages/apt` lists one package per line. Run apt through `apt_get` (root via `run_as_root`,
  noninteractive). Never run `apt-get autoremove`, `purge`, or `dist-upgrade`. Tools apt lacks
  go in `linux_extras` (official installers into `~/.local/bin`, downloaded to a file before running)
  and must not edit tracked shell configuration. On pacman systems, `linux_extras` installs only
  git-credential-github-app; starship, mise, and uv come from `packages/pacman`, and doctor warns
  about copies of them in `~/.local/bin` without deleting them.
- pacman: `packages/pacman` mirrors `packages/apt` with Arch names. Run pacman through
  `pacman_as_root` (root via `run_as_root`). Never cause a partial upgrade: never run `pacman -Sy`
  without `-u`. Refresh only with a full `pacman -Syu --noconfirm`; install with
  `-S --needed --noconfirm`; upgrade one package or a list with `-Syu`. Never run `-Rs` or `-Rn`.
  List upgradable packages with `checkupdates` (pacman-contrib, in `packages/pacman`), which syncs
  a temporary database copy. Without it, fall back to `pacman -Qu` and warn that it may be stale.
- Pi: Git allow-lists customizations. `~/.pi/agent/settings.json` is local to each machine and
  untracked. Shared keys and packages live in `stow/pi/.pi/agent/settings.shared.json`, which
  Stow never links; dot merges it in and installs or removes packages (only ones it installed).
  `~/.pi/agent/mcp.json` works the same way with `mcp.shared.json`; `macosMcpServers` are macOS only.
  Pi extension dependencies install in `stow/pi/.pi` (Pi resolves imports from the real path),
  through `dot init --only pi`. Keep npm scripts disabled. The workspace's
  `pnpm-workspace.yaml` lists the dependencies that pnpm may build in `allowBuilds`.
  Never include credentials or local development package paths. Re-add local packages with `pi install`.
- Rex: install only when missing, from the Bleeding Edge appcast, after signature, team ID,
  bundle ID, and notarization checks. Never replace, launch, or restart an existing app.
  On Linux, install only when missing through Superlogical's installer and its signed apt or
  pacman repository (snapshot channel); the system package manager owns updates.
  Rex's updater owns updates. Keep Remote Control enabled and import missing themes with
  `init.lua`'s `import_*` actions. Preserve terminfo and missing-skill setup offers.
  Keep generated theme IDs, the registry, `ssh_config`, and `terminfo-hosts` local.
  Do not bind a theme shortcut or add Neovim or Twitch integration.
- Fish: Fisher installs declared `fish_plugins` outside the repo. Never commit plugin files,
  `fish_variables`, or generated completions.
- Personal desktops: fonts, browse, Cua and both 1Password packages are defaults. Do not probe a display manager. Run Cua and browse before Pi. Keep SSH forwarding and skip remote GUI permission prompts.
- Cua Driver: ask before stopping a running daemon and warn about interrupted computer-use
  sessions. Abort if it does not stop. Stow never installs or launches it.
  The human approves macOS permission dialogs.
- browse: install only when missing, with `--no-setup`; browse updates itself. Never let
  `browse install` edit agent configs (Pi's entry is in mcp.shared.json). Pairing a browser
  is a person step: dot init offers it, and only the human can complete it. Keep ~/.local/share/browse local.
- Mise: never pin global runtime versions here. Node.js stays with pnpm unless explicitly migrated.
- Skills: use `sfw pnpx skills add/list/update/remove`. `dot update` fetches updates for skills in the lock, except Cua Driver, and asks before applying them. There is no `dot skills` command. `dot skills-check` only reads the lock.
  Stow links `stow/skills/.config/skills/config.yaml`. With Skills 1.11.0 or later, the defaults
  select global copies for Universal. Without these defaults, use `-g` and add `-a universal --copy`
  for imports. Explicit links, not Stow, manage shared skills and their tracked native lock.
  Never clear the lock during stow. Edit only locally maintained skills.
  Before adapting imports, remove their lock entry without deleting files.
  Exception: keep Cua Driver's lock entry and limit local edits to `LOCAL.md` and the read-first
  note in `SKILL.md`. Restore those after updates. Commit or stash edits before CLI updates.
  Record upstream SHAs in import/update commit messages when known.

## VALIDATION

- `dot lint` must pass. It runs shellcheck, shfmt, and the bats tests, pinned in `.mise.toml`
  and run through `mise exec`; the bats tests run on `/bin/bash`. Then it parses the tracked Fish
  files (when Fish is installed) and runs the Pi extension checks (packaged ones only when
  `dot init --only pi` installed their dependencies). Run `mise trust` and `mise install` once per machine.
  Style comes from `.editorconfig` and `.shellcheckrc`.
- Run `dot doctor` after setup behavior changes. Use `dot info` for paths, runtimes, and status.
- `dot hooks` installs the tracked pre-push hook and repo filters. The hook runs
  `dot secret-scan` and `dot lint`. CI runs them on macOS and Ubuntu, plus `dot init --only stow,skills`,
  `dot doctor --only stow,skills`, and `dot unstow` in an empty HOME.
- The secret scanner never prints values. It skips ignored files, submodules, and history.
  Execution errors must fail the command. Reviewed exceptions in `.secret-scan-allowlist`
  match an exact source-line SHA-256 plus path. Never use whole-file or directory exclusions.
- Stow backs up blocking paths under the local dot state directory's `backups/<timestamp>/`.
  See [Stow](dot/lib/components/stow.md) for locations and state recovery.
