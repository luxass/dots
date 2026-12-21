#!/usr/bin/env bats
# dot check-packages: the installed count and the missing packages of each
# package list, against a stub Homebrew, and a stub dpkg-query on Ubuntu,
# that record every call. Nothing is installed.
#
# On Bash 3.2 a failing [[ ]] fails a test only as its last command, so every
# [[ ]] here ends with `|| false`.
# shellcheck disable=SC2329 # the package functions call the stubs

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  BASE_LIST="$DOT_PACKAGES_DIR/bundle"
  WORK_LIST="$DOT_PACKAGES_DIR/bundle.work"
  APT_LIST="$DOT_PACKAGES_DIR/apt"
  COMMAND_LOG="$DOT_TEST_TMP/commands"
  # Comments and taps are not packages, so they are not counted.
  printf 'tap "example/tools"\n# Tools\nbrew "bat"\nbrew "kubectl"\ncask "ghostty"\n' >"$BASE_LIST"
  printf 'brew "kind"\nbrew "kubectl"\n' >"$WORK_LIST"
  printf '# Tools\nbat\nfd-find\nripgrep\n' >"$APT_LIST"
  : >"$COMMAND_LOG"

  # What the stub Homebrew reports, as space-separated names.
  installed_formulas="bat kind kubectl"
  installed_casks="ghostty"
  failing_brew_call=""
  # What the stub dpkg-query prints: one "<status> <name>" line for each package.
  dpkg_packages=$'ii  bat\nii  fd-find\nii  ripgrep'
  dpkg_query_status=0
  homebrew_require() { return 0; }
  # check-packages only reads. A call that needs root fails the command.
  run_as_root() {
    printf 'run_as_root %s\n' "$*" >>"$COMMAND_LOG"
    return 1
  }
}

teardown() {
  cleanup_dot_test
}

# brew: log the call, fail the one named in failing_brew_call, and answer the
# listing calls from the variables above. Any other call fails.
brew() {
  printf 'brew %s\n' "$*" >>"$COMMAND_LOG"
  [[ "$*" != "$failing_brew_call" ]] || return 1
  case "$*" in
    'list --formula -1') tr ' ' '\n' <<<"$installed_formulas" ;;
    'list --cask -1') tr ' ' '\n' <<<"$installed_casks" ;;
    *) return 1 ;;
  esac
}

# dpkg-query: log the call and print dpkg_packages.
dpkg-query() {
  printf 'dpkg-query %s\n' "$1" >>"$COMMAND_LOG"
  printf '%s\n' "$dpkg_packages"
  return "$dpkg_query_status"
}

# apt-get: package_manager_require needs it to exist. check-packages never runs it.
apt-get() {
  printf 'apt-get %s\n' "$*" >>"$COMMAND_LOG"
  return 1
}

# commands_run: the distinct calls the stubs logged, sorted.
commands_run() {
  sort -u "$COMMAND_LOG"
}

@test "check-packages reports the installed count of each list and says when nothing is missing" {
  run cmd_check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"Checking installed packages"*"✓ bundle: 3/3 installed"*"✓ bundle.work: 2/2 installed"*"✓ All packages are installed" ]] || false
  [[ "$output" != *"Missing from"* ]] || false
  [[ "$output" != *"dot init --only packages"* ]] || false
  # Only the two listings ran.
  [ "$(commands_run)" = $'brew list --cask -1\nbrew list --formula -1' ]
}

@test "check-packages lists the missing packages of each list and says to run dot init --only packages" {
  installed_formulas="kubectl"
  installed_casks=""

  run cmd_check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ bundle: 1/3 installed"*"⚠ Missing from bundle (2):"$'\n  brew bat\n  cask ghostty\n'* ]] || false
  [[ "$output" == *"✓ bundle.work: 1/2 installed"*"⚠ Missing from bundle.work (1):"$'\n  brew kind\n'* ]] || false
  [[ "$output" == *"Run 'dot init --only packages' to install missing packages" ]] || false
  [[ "$output" != *"All packages are installed"* ]] || false
  [ "$(commands_run)" = $'brew list --cask -1\nbrew list --formula -1' ]
}

@test "check-packages reports only the base list when there is no work list" {
  rm "$WORK_LIST"

  run cmd_check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ bundle: 3/3 installed"*"✓ All packages are installed" ]] || false
  [[ "$output" != *"bundle.work"* ]] || false
}

@test "check-packages fails when the base list file is missing, and does not call it complete" {
  rm "$BASE_LIST"

  run cmd_check_packages
  [ "$status" -eq 1 ]
  output_has "Package list not found: "
  output_lacks "All packages are installed"
}

@test "check-packages fails when Homebrew cannot list its packages" {
  failing_brew_call='list --formula -1'

  run cmd_check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to list installed brew packages"* ]] || false
  [[ "$output" != *"bundle:"* ]] || false
  [[ "$output" != *"Missing from"* ]] || false
  [[ "$output" != *"All packages are installed"* ]] || false

  failing_brew_call='list --cask -1'
  run cmd_check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to list installed cask packages"* ]] || false
  [[ "$output" != *"All packages are installed"* ]] || false
}

@test "check-packages fails when the work Brewfile contains a cask" {
  printf 'brew "kind"\ncask "slack"\n' >"$WORK_LIST"

  run cmd_check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"✓ bundle: 3/3 installed"*"✗ Work Brewfile contains cask 'slack'; casks belong in packages/bundle" ]] || false
  [[ "$output" != *"bundle.work:"* ]] || false
  [[ "$output" != *"All packages are installed"* ]] || false
}

@test "check-packages on Ubuntu reads packages/apt and asks only dpkg-query" {
  use_platform_for_test ubuntu
  # rc: removed, with its configuration files left. That is not installed.
  dpkg_packages=$'ii  bat\nrc  fd-find\nii  zsh'

  run cmd_check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ apt: 1/3 installed"*"⚠ Missing from apt (2):"$'\n  apt fd-find\n  apt ripgrep\n'*"Run 'dot init --only packages' to install missing packages" ]] || false
  # The Brewfiles are macOS only.
  [[ "$output" != *"bundle"* ]] || false
  [ "$(commands_run)" = 'dpkg-query -W' ]
}

@test "check-packages on Ubuntu says when every apt package is installed" {
  use_platform_for_test ubuntu

  run cmd_check_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ apt: 3/3 installed"*"✓ All packages are installed" ]] || false
  [[ "$output" != *"Missing from"* ]] || false
  [ "$(commands_run)" = 'dpkg-query -W' ]
}

@test "check-packages on Ubuntu fails when dpkg-query cannot list packages" {
  use_platform_for_test ubuntu
  dpkg_packages=""
  dpkg_query_status=2

  # dot runs with pipefail, which is what makes a failed dpkg-query count.
  set -o pipefail
  run cmd_check_packages
  set +o pipefail
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to list installed apt packages"* ]] || false
  [[ "$output" != *"apt:"* ]] || false
  [[ "$output" != *"Missing from"* ]] || false
}

@test "check-packages on Arch reads packages/pacman and asks only pacman -Qq" {
  use_platform_for_test arch
  printf '# Tools\nbat\nfd\nripgrep\n' >"$DOT_PACKAGES_DIR/pacman"
  pacman() {
    printf 'pacman %s\n' "$*" >>"$COMMAND_LOG"
    [ "$*" = -Qq ] || return 1
    printf 'bat\nzsh\n'
  }

  run cmd_check_packages
  [ "$status" -eq 0 ]
  output_has "✓ pacman: 1/3 installed" "⚠ Missing from pacman (2):" $'  pacman fd\n  pacman ripgrep'
  [ "$(commands_run)" = 'pacman -Qq' ]
}

@test "check-packages rejects extra arguments before it asks the package manager" {
  run cmd_check_packages bundle
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Unexpected argument: bundle" ]
  [ ! -s "$COMMAND_LOG" ]
}

@test "check-packages fails on a platform without a supported package manager" {
  DOT_OS=linux
  DOT_DISTRO=fedora
  DOT_PACKAGE_MANAGER=""

  run cmd_check_packages
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ No supported package manager on fedora"* ]] || false
  [[ "$output" != *"Checking installed packages"* ]] || false
  [ ! -s "$COMMAND_LOG" ]
}
