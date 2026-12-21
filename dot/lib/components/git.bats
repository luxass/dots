#!/usr/bin/env bats
# Git component: the private starter files, the platform.conf link, the
# repository hooks and filters, and the identity and CA bundle checks.
# Files go in a temporary HOME. Repository settings go to a throwaway
# repository through a redefined repo_git, never to the dotfiles repository.
# The secret scan has its own tests (dot/lib/secret-scan.bats).
#
# On Bash 3.2 a failing [[ ]] fails a test only as its last command, so every
# [[ ]] here ends with `|| false`.
# shellcheck disable=SC2329 # the git functions call repo_git and the check stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  git_home="$HOME/.config/git"

  # No Git hook variables and no Git configuration from this machine.
  unset_git_repository_environment
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  export GIT_AUTHOR_NAME='Dot Test' GIT_AUTHOR_EMAIL='dot-test@example.invalid'
  export GIT_COMMITTER_NAME='Dot Test' GIT_COMMITTER_EMAIL='dot-test@example.invalid'

  # repo_git runs Git in the dotfiles repository. Send it to the fixture, so
  # no test can write the real repository's configuration.
  fixture_repo="$DOT_TEST_TMP/repo"
  repo_git() { git -C "$fixture_repo" "$@"; }
}

teardown() {
  cleanup_dot_test
}

# create_fixture_repository: the throwaway repository that repo_git uses.
create_fixture_repository() {
  git init -q "$fixture_repo"
}

# fixture_config KEY: print a setting of the fixture repository, or fail.
fixture_config() {
  git -C "$fixture_repo" config --local --get "$1"
}

# use_git_config_in_home: let `git config --global` read ~/.config/git/config
# in the temporary HOME. For tests that create no repository.
use_git_config_in_home() {
  unset GIT_CONFIG_GLOBAL
  mkdir -p "$git_home"
}

# link_tracked_git_config: link the tracked Git configuration files into the
# temporary HOME, as Stow does. The tests read them and never print a value.
link_tracked_git_config() {
  local name

  use_git_config_in_home
  for name in config linux.conf macos.conf; do
    ln -s "$GIT_CONFIG_DIR/$name" "$git_home/$name"
  done
}

# effective_ca_bundle: the CA bundle path the configuration in HOME names.
effective_ca_bundle() {
  git config --global --includes --path --get http.sslCAInfo
}

@test "git_create_private_starters creates local.conf and extras/work.conf for the owner only" {
  umask 022

  run git_create_private_starters
  [ "$status" -eq 0 ]
  [[ "$output" == *"Created ~/.config/git/local.conf"*"Created ~/.config/git/extras/work.conf"* ]] || false
  [ "$(find "$git_home/local.conf" -perm 0600)" = "$git_home/local.conf" ]
  [ "$(find "$git_home/extras/work.conf" -perm 0600)" = "$git_home/extras/work.conf" ]
  [ "$(find "$git_home/extras" -maxdepth 0 -perm 0700)" = "$git_home/extras" ]
  # The starters hold inactive examples: every line is a comment or blank.
  assert_fails grep -Ev '^(#|$)' "$git_home/local.conf" "$git_home/extras/work.conf"
}

@test "git_create_private_starters does not change the caller's umask" {
  umask 022

  git_create_private_starters
  [ "$(umask)" = 0022 ]
}

@test "git_create_private_starters keeps an existing file and creates only the missing one" {
  mkdir -p "$git_home"
  printf '[user]\n\tname = Mine\n' >"$git_home/local.conf"
  chmod 0644 "$git_home/local.conf"

  run git_create_private_starters
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Created ~/.config/git/extras/work.conf" ]
  [ "$(cat "$git_home/local.conf")" = $'[user]\n\tname = Mine' ]
  [ "$(find "$git_home/local.conf" -perm 0644)" = "$git_home/local.conf" ]
  [ -f "$git_home/extras/work.conf" ]
}

@test "git_create_private_starters leaves a link alone, even a dangling one" {
  # The links' directory exists, so a write through a link would create a file.
  mkdir -p "$git_home/extras" "$DOT_TEST_TMP/elsewhere"
  ln -s "$DOT_TEST_TMP/elsewhere/local.conf" "$git_home/local.conf"
  ln -s "$DOT_TEST_TMP/elsewhere/work.conf" "$git_home/extras/work.conf"

  run git_create_private_starters
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(readlink "$git_home/local.conf")" = "$DOT_TEST_TMP/elsewhere/local.conf" ]
  [ "$(readlink "$git_home/extras/work.conf")" = "$DOT_TEST_TMP/elsewhere/work.conf" ]
  [ -z "$(find "$DOT_TEST_TMP/elsewhere" -mindepth 1)" ]
}

@test "git_create_private_starters a second time prints nothing and changes nothing" {
  git_create_private_starters
  printf '[includeIf "gitdir:~/work/"]\n\tpath = extras/work.conf\n' >>"$git_home/local.conf"
  cp -R "$git_home" "$DOT_TEST_TMP/before"

  run git_create_private_starters
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  diff -r "$git_home" "$DOT_TEST_TMP/before"
}

@test "git_create_private_starters fails when ~/.config/git cannot be a directory" {
  mkdir -p "$HOME/.config"
  printf 'not a directory\n' >"$git_home"

  run git_create_private_starters
  [ "$status" -eq 1 ]
  [[ "$output" != *"Created"* ]] || false
  [ "$(cat "$git_home")" = 'not a directory' ]
}

@test "git_platform_config_name is macos.conf on macOS and linux.conf on Ubuntu" {
  [ "$(git_platform_config_name)" = macos.conf ]

  use_platform_for_test ubuntu
  [ "$(git_platform_config_name)" = linux.conf ]

  DOT_OS=unknown
  assert_fails git_platform_config_name
}

@test "git_link_platform_config links platform.conf to macos.conf on macOS, as a relative link" {
  run git_link_platform_config
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Linked ~/.config/git/platform.conf -> macos.conf" ]
  [ "$GIT_PLATFORM_CONFIG" = "$git_home/platform.conf" ]
  [ "$(readlink "$GIT_PLATFORM_CONFIG")" = macos.conf ]
}

@test "git_link_platform_config links platform.conf to linux.conf on Ubuntu, as a relative link" {
  use_platform_for_test ubuntu

  run git_link_platform_config
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Linked ~/.config/git/platform.conf -> linux.conf" ]
  [ "$(readlink "$GIT_PLATFORM_CONFIG")" = linux.conf ]
}

@test "Arch Git signs through the SSH agent without rewriting unattended HTTPS fetches" {
  use_platform_for_test arch
  link_tracked_git_config
  git_link_platform_config

  [ "$(git config --global --includes --get commit.gpgsign)" = true ]
  [ "$(git config --global --includes --get tag.gpgsign)" = true ]
  [ "$(git config --global --includes --get gpg.format)" = ssh ]
  [ "$(git config --global --includes --get gpg.ssh.program)" = ssh-keygen ]
  [ -n "$(git config --global --includes --get user.signingkey)" ]
  local url=https://github.com/example/public.git
  [ "$(git -C "$HOME" ls-remote --get-url "$url")" = "$url" ]
}

@test "git_link_platform_config does nothing on an OS without a platform file" {
  DOT_OS=unknown

  run git_link_platform_config
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -L "$GIT_PLATFORM_CONFIG" ]
}

@test "git_link_platform_config backs up a file at platform.conf and replaces it" {
  mkdir -p "$git_home"
  printf '[core]\n\teditor = vi\n' >"$GIT_PLATFORM_CONFIG"

  run git_link_platform_config
  [ "$status" -eq 0 ]
  [[ "$output" == *"Backed up ~/.config/git/platform.conf"* ]] || false
  [ "$(readlink "$GIT_PLATFORM_CONFIG")" = macos.conf ]
  [ "$(cat "$BACKUP_ROOT/$DOT_RUN_ID/.config/git/platform.conf")" = $'[core]\n\teditor = vi' ]
}

@test "git_link_platform_config backs up a link to another file and replaces it" {
  use_platform_for_test ubuntu
  git_link_platform_config
  use_platform_for_test darwin

  run git_link_platform_config
  [ "$status" -eq 0 ]
  [ "$(readlink "$GIT_PLATFORM_CONFIG")" = macos.conf ]
  [ "$(readlink "$BACKUP_ROOT/$DOT_RUN_ID/.config/git/platform.conf")" = linux.conf ]
}

@test "git_link_platform_config leaves a correct link alone and prints nothing" {
  git_link_platform_config

  run git_link_platform_config
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(readlink "$GIT_PLATFORM_CONFIG")" = macos.conf ]
  [ ! -e "$BACKUP_ROOT" ]
}

@test "git_install_hooks sets the hooks path and the skills lock filter in the repository" {
  create_fixture_repository

  run git_install_hooks
  [ "$status" -eq 0 ]
  [[ "$output" == *"Git hooks path set to .githooks"*"Skills lock filter configured"* ]] || false
  [ "$(fixture_config core.hooksPath)" = .githooks ]
  [ "$(fixture_config filter.skills-lock.clean)" = "$GIT_SKILLS_LOCK_CLEAN" ]

  # A second run keeps one value for each setting.
  git_install_hooks
  [ "$(git -C "$fixture_repo" config --local --get-all core.hooksPath)" = .githooks ]
  [ "$(git -C "$fixture_repo" config --local --get-all filter.skills-lock.clean)" = "$GIT_SKILLS_LOCK_CLEAN" ]
}

@test "git_install_hooks removes the obsolete Pi settings filter" {
  create_fixture_repository
  git -C "$fixture_repo" config filter.pi-settings.clean 'jq -S .'

  run git_install_hooks
  [ "$status" -eq 0 ]
  assert_fails fixture_config filter.pi-settings.clean
  [ "$(fixture_config filter.skills-lock.clean)" = "$GIT_SKILLS_LOCK_CLEAN" ]
}

@test "git_install_hooks fails with a message outside a Git repository" {
  mkdir "$fixture_repo"

  run git_install_hooks
  [ "$status" -eq 1 ]
  [[ "$output" == *"is not a Git repository"* ]] || false
  [[ "$output" != *"Git hooks path set"* ]] || false
  [ -z "$(find "$fixture_repo" -mindepth 1)" ]
}

@test "git_check_hooks passes without warnings after git_install_hooks" {
  create_fixture_repository
  git_install_hooks

  run git_check_hooks
  [ "$status" -eq 0 ]
  [ "$output" = $'✓ Git hooks path\n✓ Skills lock filter' ]
}

@test "git_check_hooks warns, without failing, when the hooks path or the filter is missing" {
  create_fixture_repository

  run git_check_hooks
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠ Git hooks path is not .githooks; run 'dot hooks'"* ]] || false
  [[ "$output" == *"⚠ Skills lock filter is not configured; run 'dot hooks'"* ]] || false

  git -C "$fixture_repo" config core.hooksPath .githooks
  run git_check_hooks
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ Git hooks path"* ]] || false
  [[ "$output" == *"⚠ Skills lock filter is not configured"* ]] || false

  # Another hooks directory and the filter: only the hooks path warns.
  git -C "$fixture_repo" config core.hooksPath .husky
  git -C "$fixture_repo" config filter.skills-lock.clean "$GIT_SKILLS_LOCK_CLEAN"
  run git_check_hooks
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠ Git hooks path is not .githooks"* ]] || false
  [[ "$output" == *"✓ Skills lock filter"* ]] || false
}

@test "git_check_identity passes when HOME links the tracked configuration" {
  link_tracked_git_config

  run git_check_identity
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ Git configuration link"*"✓ Public Git default user.name"*"✓ Public Git default user.email"* ]] || false
  [[ "$output" != *"✗"* ]] || false
}

@test "git_check_identity fails when a local include blanks the effective identity" {
  link_tracked_git_config
  printf '[user]\n\tname =\n' >"$git_home/local.conf"

  run git_check_identity
  [ "$status" -eq 1 ]
  [[ "$output" == *"✓ Git configuration link"* ]] || false
  [[ "$output" == *"✗ Effective Git user.name is missing; check your local includes"* ]] || false
  [[ "$output" != *"Effective Git user.email"* ]] || false
}

@test "git_check_identity fails when HOME has its own configuration without an identity" {
  use_git_config_in_home
  printf '[core]\n\teditor = vi\n' >"$git_home/config"

  run git_check_identity
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Git configuration link is missing at ~/.config/git/config; run 'dot stow'"* ]] || false
  [[ "$output" == *"✗ Effective Git user.name is missing"*"✗ Effective Git user.email is missing"* ]] || false
}

@test "git_check_ca_bundle fails when the configuration in HOME names no bundle" {
  use_git_config_in_home

  run git_check_ca_bundle
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Git CA bundle is missing or overridden; check Homebrew ca-certificates and ~/.config/git/config" ]

  use_platform_for_test ubuntu
  run git_check_ca_bundle
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Git CA bundle is missing or overridden; check system ca-certificates and ~/.config/git/config" ]
}

@test "git_check_ca_bundle passes when Git uses the tracked bundle and this machine has the file" {
  local bundle label=Homebrew

  # The bundle is a real file outside the repository: Homebrew's on macOS, the
  # system's on Linux. So check as the platform this machine is. Read only.
  detect_platform
  if is_linux; then
    label=system
  fi
  link_tracked_git_config
  git_link_platform_config
  bundle="$(effective_ca_bundle)"
  [ -s "$bundle" ] || skip "this machine has no CA bundle at $bundle"

  run git_check_ca_bundle
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Git $label CA bundle" ]
}

@test "git_check_ca_bundle fails when a local include names another bundle" {
  # As the platform this machine is, so the override is the only problem.
  detect_platform
  link_tracked_git_config
  git_link_platform_config
  printf 'not a real certificate\n' >"$DOT_TEST_TMP/other.pem"
  printf '[http]\n\tsslCAInfo = %s\n' "$DOT_TEST_TMP/other.pem" >"$git_home/local.conf"

  run git_check_ca_bundle
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Git CA bundle is missing or overridden"* ]] || false
}

@test "git_check_ca_bundle fails when the tracked bundle is not on this machine" {
  local bundle

  # The other platform's bundle: the system's on macOS, Homebrew's on Linux.
  detect_platform
  if is_linux; then
    use_platform_for_test darwin
  else
    use_platform_for_test ubuntu
  fi
  link_tracked_git_config
  git_link_platform_config
  bundle="$(effective_ca_bundle)"
  [ ! -e "$bundle" ] || skip "this machine has a file at $bundle"

  run git_check_ca_bundle
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Git CA bundle is missing or overridden"* ]] || false
}

@test "git install creates the starters, links the platform file, and configures the repository" {
  create_fixture_repository

  run component_git_install
  [ "$status" -eq 0 ]
  [ -f "$git_home/local.conf" ]
  [ -f "$git_home/extras/work.conf" ]
  [ "$(readlink "$GIT_PLATFORM_CONFIG")" = macos.conf ]
  [ "$(fixture_config core.hooksPath)" = .githooks ]
  [ "$(fixture_config filter.skills-lock.clean)" = "$GIT_SKILLS_LOCK_CLEAN" ]
}

@test "git install stops before the link and the repository when the starters fail" {
  create_fixture_repository
  # Only the starters are blocked: the link and the settings could still be made.
  mkdir -p "$git_home"
  printf 'not a directory\n' >"$git_home/extras"

  run component_git_install
  [ "$status" -eq 1 ]
  [ "$(cat "$git_home/extras")" = 'not a directory' ]
  [ ! -L "$GIT_PLATFORM_CONFIG" ]
  assert_fails fixture_config core.hooksPath
  assert_fails fixture_config filter.skills-lock.clean
}

@test "git check needs the platform link that git install creates" {
  # The other parts have their own tests. Here they pass.
  git_check_hooks() { :; }
  git_check_identity() { :; }
  git_check_ca_bundle() { :; }
  report_secret_scan() { :; }
  link_tracked_git_config

  run component_git_check
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Git platform overrides (macos.conf) is missing at ~/.config/git/platform.conf; run 'dot init --only git'" ]

  git_link_platform_config
  run component_git_check
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Git platform overrides (macos.conf)" ]
}

@test "git check runs every part and fails when one of them fails" {
  git_check_hooks() { printf 'hooks\n'; }
  git_check_identity() {
    printf 'identity\n'
    return 1
  }
  git_check_ca_bundle() { printf 'ca bundle\n'; }
  report_secret_scan() { printf 'secret scan\n'; }
  link_tracked_git_config
  git_link_platform_config

  run component_git_check
  [ "$status" -eq 1 ]
  [[ "$output" == *"hooks"*"identity"*"Git platform overrides (macos.conf)"*"ca bundle"*"secret scan"* ]] || false
}
