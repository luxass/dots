#!/usr/bin/env bats
# Stow link checks and recovery.

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
}

teardown() {
  cleanup_dot_test
}

setup_stow_fixture() {
  command -v stow >/dev/null || skip "GNU Stow is required"

  # dot resolves its checkout path; use the same base for relative links on macOS.
  DOT_TEST_TMP="$(realpath "$DOT_TEST_TMP")"
  HOME="$DOT_TEST_TMP/home"
  XDG_STATE_HOME="$HOME/.local/state"
  STOW_FIXTURE="$DOT_TEST_TMP/checkout"
  local package
  for package in "${STOW_PACKAGES[@]}"; do
    mkdir -p "$STOW_FIXTURE/stow/$package"
  done
  cp -R "$DOT_TEST_ROOT" "$STOW_FIXTURE/dot"
  mkdir -p "$STOW_FIXTURE/stow/git/.config/git"
  printf 'managed ignore\n' >"$STOW_FIXTURE/stow/git/dot-gitignore"
  printf 'managed config\n' >"$STOW_FIXTURE/stow/git/.config/git/config"
  cd "$STOW_FIXTURE" || return 1
}

@test "dot stow and unstow manage only the Skills CLI configuration" {
  setup_stow_fixture
  cp -R "$DOT_TEST_ROOT/../stow/skills" "$STOW_FIXTURE/stow/"
  local config="$HOME/.config/skills/config.yaml"
  mkdir -p "$HOME/.agents/skills"
  printf 'local skill\n' >"$HOME/.agents/skills/local.md"

  /bin/bash "$STOW_FIXTURE/dot/bin/dot" stow
  same_path "$config" "$STOW_FIXTURE/stow/skills/.config/skills/config.yaml"

  /bin/bash "$STOW_FIXTURE/dot/bin/dot" unstow
  [[ ! -L "$config" && ! -e "$config" ]] || false
  [ "$(<"$HOME/.agents/skills/local.md")" = "local skill" ]
}

@test "dot stow backs up an absolute link and replaces it with a relative link" {
  setup_stow_fixture
  local source="$STOW_FIXTURE/stow/git/dot-gitignore"
  ln -s "$source" "$HOME/.gitignore"

  run /bin/bash "$STOW_FIXTURE/dot/bin/dot" --yes stow
  [ "$status" -eq 0 ]
  [ -L "$HOME/.gitignore" ]
  [[ "$(readlink "$HOME/.gitignore")" != /* ]] || false
  same_path "$HOME/.gitignore" "$source"

  local backups=("$BACKUP_ROOT"/*)
  [ "${#backups[@]}" -eq 1 ]
  [ "$(readlink "${backups[0]}/.gitignore")" = "$source" ]

  run /bin/bash "$STOW_FIXTURE/dot/bin/dot" stow
  [ "$status" -eq 0 ]
  [[ "$output" != *"Backed up"* ]] || false
  same_path "$HOME/.gitignore" "$source"
}

@test "dot stow preserves a blocking file and a link to an old checkout in backups" {
  setup_stow_fixture
  local old_config="$DOT_TEST_TMP/old-checkout/stow/git/.config/git/config"
  mkdir -p "$(dirname "$old_config")" "$HOME/.config/git"
  printf 'old checkout config\n' >"$old_config"
  printf 'local ignore\n' >"$HOME/.gitignore"
  ln -s "$old_config" "$HOME/.config/git/config"

  run /bin/bash "$STOW_FIXTURE/dot/bin/dot" --yes stow
  [ "$status" -eq 0 ]
  [ -L "$HOME/.gitignore" ]
  same_path "$HOME/.gitignore" "$STOW_FIXTURE/stow/git/dot-gitignore"
  [ -L "$HOME/.config/git/config" ]
  same_path "$HOME/.config/git/config" "$STOW_FIXTURE/stow/git/.config/git/config"

  local backups=("$BACKUP_ROOT"/*)
  [ "${#backups[@]}" -eq 1 ]
  [ -f "${backups[0]}/.gitignore" ]
  [ ! -L "${backups[0]}/.gitignore" ]
  [ "$(<"${backups[0]}/.gitignore")" = "local ignore" ]
  [ "$(readlink "${backups[0]}/.config/git/config")" = "$old_config" ]
  [ "$(<"$old_config")" = "old checkout config" ]
}

@test "dot stow previews every conflict and moves nothing without approval" {
  setup_stow_fixture
  mkdir -p "$HOME/.config/git"
  printf 'local ignore\n' >"$HOME/.gitignore"
  printf 'local config\n' >"$HOME/.config/git/config"

  run /bin/bash "$STOW_FIXTURE/dot/bin/dot" stow </dev/null
  [ "$status" -eq 1 ]
  [[ "$output" == *'~/.gitignore'* && "$output" == *'~/.config/git/config'* ]] || false
  [[ "$output" == *'Move these paths to'* && "$output" == *'no paths moved'* ]] || false
  [ "$(<"$HOME/.gitignore")" = 'local ignore' ]
  [ "$(<"$HOME/.config/git/config")" = 'local config' ]
  [ ! -e "$BACKUP_ROOT" ]
}

@test "dot stow backs up a folded directory link without changing its target" {
  setup_stow_fixture
  local old_config="$DOT_TEST_TMP/old-checkout/git"
  mkdir -p "$old_config" "$HOME/.config"
  printf 'old config\n' >"$old_config/config"
  ln -s "$old_config" "$HOME/.config/git"

  run /bin/bash "$STOW_FIXTURE/dot/bin/dot" --yes stow
  [ "$status" -eq 0 ]
  [ ! -L "$HOME/.config/git" ]
  same_path "$HOME/.config/git/config" "$STOW_FIXTURE/stow/git/.config/git/config"
  local backups=("$BACKUP_ROOT"/*)
  [ "${#backups[@]}" -eq 1 ]
  [ "$(readlink "${backups[0]}/.config/git")" = "$old_config" ]
  [ "$(<"$old_config/config")" = 'old config' ]
}

@test "dot stow removes a dead link from a removed package and leaves other dead links alone" {
  setup_stow_fixture
  # Keep .config in the scan without giving Stow a reason to visit the removed folder.
  mkdir -p "$STOW_FIXTURE/stow/starship/.config"
  printf 'managed prompt\n' >"$STOW_FIXTURE/stow/starship/.config/starship.toml"
  local conf_dir="$HOME/.config/removed-package"
  mkdir -p "$conf_dir" "$HOME/.local/bin"
  ln -s ../../../checkout/stow/removed-package/.config/removed-package/removed.conf "$conf_dir/removed.conf"
  ln -s "$STOW_FIXTURE/old-dot-entry" "$HOME/.local/bin/dot"
  ln -s "$DOT_TEST_TMP/elsewhere/missing" "$conf_dir/other.conf"

  run /bin/bash "$STOW_FIXTURE/dot/bin/dot" stow
  [ "$status" -eq 0 ]
  [[ "$output" == *"Removed dead link ~/.config/removed-package/removed.conf"* ]] || false
  [ ! -L "$conf_dir/removed.conf" ]
  [ ! -e "$conf_dir/removed.conf" ]
  [ "$(readlink "$HOME/.local/bin/dot")" = "$STOW_FIXTURE/old-dot-entry" ]
  [ "$(readlink "$conf_dir/other.conf")" = "$DOT_TEST_TMP/elsewhere/missing" ]
  [ -L "$HOME/.config/starship.toml" ]
  same_path "$HOME/.config/starship.toml" "$STOW_FIXTURE/stow/starship/.config/starship.toml"
}

@test "dot stow removes nested links left by a deleted Pi extension" {
  setup_stow_fixture
  local extension=".pi/agent/extensions/old"
  local source="$STOW_FIXTURE/stow/pi/$extension" target="$HOME/$extension"
  mkdir -p "$source/styles"
  printf 'other\n' >"$source/../other.ts"
  printf 'theme\n' >"$source/styles/theme"
  printf 'entry\n' >"$source/index.ts"
  /bin/bash "$STOW_FIXTURE/dot/bin/dot" stow
  same_path "$target/styles/theme" "$source/styles/theme"

  rm -r "$source"
  ln -s "$DOT_TEST_TMP/missing" "$target/styles/local"
  /bin/bash "$STOW_FIXTURE/dot/bin/dot" stow
  [ ! -L "$target/index.ts" ]
  [ ! -L "$target/styles/theme" ]
  [ -L "$target/styles/local" ]
}

@test "stow_broken_links reports only broken links into the repository" {
  local conf_dir="$HOME/.config/fish/conf.d"
  mkdir -p "$HOME/.local/bin" "$HOME/.agents" "$conf_dir"

  # Broken links into the repository: absolute, relative, and a moved entry point.
  ln -s "$DOTFILES_DIR/dot-entry-that-moved" "$HOME/.local/bin/dot"
  ln -s "$(relative_path_to_root "$HOME/.agents")${DOTFILES_DIR#/}/shared/missing-skills" "$HOME/.agents/skills"
  ln -s "$(relative_path_to_root "$conf_dir")${DOTFILES_DIR#/}/stow/fish/.config/fish/conf.d/removed.fish" "$conf_dir/removed.fish"
  # Not reported: a working link into the repository, and a broken link elsewhere.
  ln -s "$DOTFILES_DIR/README.md" "$HOME/.local/bin/readme"
  ln -s /elsewhere/missing "$HOME/.local/bin/other"

  run stow_broken_links
  [ "$status" -eq 0 ]
  [ "$output" = "$HOME/.agents/skills
$conf_dir/removed.fish
$HOME/.local/bin/dot" ]
}

@test "stow_broken_links prints nothing when every link works" {
  mkdir -p "$HOME/.local/bin"
  ln -s "$DOTFILES_DIR/README.md" "$HOME/.local/bin/readme"
  [ -z "$(stow_broken_links)" ]
}

@test "broken_link_fix names the command that owns each link" {
  [ "$(broken_link_fix "$HOME/.local/bin/dot")" = "dot link" ]
  [ "$(broken_link_fix "$HOME/.agents/skills")" = "dot init --only skills" ]
  [ "$(broken_link_fix "$SKILLS_STATE_LOCK")" = "dot init --only skills" ]
  [ "$(broken_link_fix "$HOME/.config/fish/conf.d/removed.fish")" = "dot stow" ]
}

@test "stow_remove_dead_links removes dead links into Stow packages only" {
  local stow_dir="$DOTFILES_DIR/stow"
  mkdir -p "$HOME/.config/removed-package" "$HOME/.local/bin"

  # A link left by a removed package, a dead dot link, a working link, and an outside link.
  ln -s "$(relative_path_to_root "$HOME/.config/removed-package")${stow_dir#/}/removed-package/.config/removed-package/config" "$HOME/.config/removed-package/config"
  ln -s "$DOTFILES_DIR/dot-entry-that-moved" "$HOME/.local/bin/dot"
  ln -s "$DOTFILES_DIR/README.md" "$HOME/.local/bin/readme"
  ln -s /elsewhere/missing "$HOME/.local/bin/other"

  run stow_remove_dead_links
  [ "$status" -eq 0 ]
  [[ "$output" == *"Removed dead link ~/.config/removed-package/config"* ]] || false
  [ ! -L "$HOME/.config/removed-package/config" ]
  [ -L "$HOME/.local/bin/dot" ]
  [ -L "$HOME/.local/bin/readme" ]
  [ -L "$HOME/.local/bin/other" ]
}

@test "stow_require installs a missing Stow with the platform's package manager" {
  local root_log="$DOT_TEST_TMP/root"
  run_as_root() { printf '%s\n' "$*" >>"$root_log"; }
  command_exists() { [[ "$1" != stow ]]; }

  use_platform_for_test ubuntu
  stow_require
  use_platform_for_test arch
  stow_require

  [ "$(<"$root_log")" = $'env DEBIAN_FRONTEND=noninteractive apt-get install -y stow\npacman -S --needed --noconfirm stow' ]
}
