#!/usr/bin/env bats
# dot package: list, add, remove, and update against a stub Homebrew that
# records every call. Nothing is installed or uninstalled.
# shellcheck disable=SC2329 # the package commands call the stubs

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  BASE_LIST="$DOT_PACKAGES_DIR/bundle"
  WORK_LIST="$DOT_PACKAGES_DIR/bundle.work"
  BREW_LOG="$DOT_TEST_TMP/brew"
  printf 'brew "bat"\nbrew "kubectl"\ncask "ghostty"\n' >"$BASE_LIST"
  printf 'brew "kind"\nbrew "kubectl"\n' >"$WORK_LIST"
  : >"$BREW_LOG"

  # What the stub Homebrew reports, as space-separated names.
  installed_formulas="bat kubectl"
  installed_casks="ghostty"
  outdated_formulas=""
  outdated_casks=""
  failing_brew_call=""
  homebrew_require() { return 0; }
}

teardown() {
  cleanup_dot_test
}

# brew: log the call, fail the one named in failing_brew_call, and answer the
# listing calls from the variables above.
brew() {
  printf '%s\n' "$*" >>"$BREW_LOG"
  [[ "$*" != "$failing_brew_call" ]] || return 1
  case "$*" in
    'list --formula -1') tr ' ' '\n' <<<"$installed_formulas" ;;
    'list --cask -1') tr ' ' '\n' <<<"$installed_casks" ;;
    'outdated --formula --quiet') tr ' ' '\n' <<<"$outdated_formulas" ;;
    'outdated --cask --quiet') tr ' ' '\n' <<<"$outdated_casks" ;;
    info\ *) [[ "$*" == *"--formula"* ]] ;;
  esac
}

# brew_changes: the calls that change the machine.
brew_changes() {
  grep -E '^(install|uninstall|upgrade|bundle) ' "$BREW_LOG" || true
}

@test "package list marks installed and missing packages in each list" {
  run cmd_package list
  [ "$status" -eq 0 ]
  [[ "$output" == *"base packages (bundle)"*"✓ bat (brew)"*"✓ ghostty (cask)"* ]] || false
  [[ "$output" == *"work packages (bundle.work)"*"✗ kind (brew) is not installed"*"✓ kubectl (brew)"* ]] || false
  [ -z "$(brew_changes)" ]
}

@test "package list stops when Homebrew cannot list its packages" {
  failing_brew_call='list --formula -1'

  run cmd_package list base
  [ "$status" -eq 1 ]
  [[ "$output" == *"Failed to list installed brew packages"* ]] || false
  [[ "$output" != *"is not installed"* ]] || false
}

@test "package add installs first, then adds the package in sorted order" {
  run cmd_package add fd
  [ "$status" -eq 0 ]
  [ "$(brew_changes)" = 'install --formula fd' ]
  [ "$(read_package_list "$BASE_LIST" | cut -f 2 | paste -sd ' ' -)" = "bat fd kubectl ghostty" ]
}

@test "package add leaves the list unchanged when the install fails" {
  cp "$BASE_LIST" "$DOT_TEST_TMP/before"
  failing_brew_call='install --formula fd'

  run cmd_package add fd brew
  [ "$status" -eq 1 ]
  [[ "$output" == *"Failed to install fd; bundle is unchanged"* ]] || false
  cmp -s "$BASE_LIST" "$DOT_TEST_TMP/before"
}

@test "package add refuses a cask in the work list and a package that is already listed" {
  run cmd_package add slack cask work
  [ "$status" -eq 1 ]
  [[ "$output" == *"Casks must be added to the base list"* ]] || false

  run cmd_package add bat
  [ "$status" -eq 0 ]
  [[ "$output" == *"'bat' is already in bundle"* ]] || false
  [ -z "$(brew_changes)" ]
}

@test "package remove uninstalls only after a yes" {
  # Without a terminal the answer is no.
  run cmd_package remove bat
  [ "$status" -eq 0 ]
  [[ "$output" == *"Removed from the package list but left installed"* ]] || false
  assert_fails package_list_entry_type "$BASE_LIST" bat
  [ -z "$(brew_changes)" ]

  DOT_YES=true run cmd_package remove kind
  [ "$status" -eq 0 ]
  [ "$(brew_changes)" = 'uninstall --formula kind' ]
}

@test "package remove from one list keeps a package that another list still has" {
  DOT_YES=true run cmd_package remove kubectl work
  [ "$status" -eq 0 ]
  [[ "$output" == *"Removed 'kubectl' from bundle.work"* ]] || false
  [[ "$output" == *"'kubectl' is still in bundle, so it stays installed"* ]] || false
  assert_fails package_list_entry_type "$WORK_LIST" kubectl
  [ "$(package_list_entry_type "$BASE_LIST" kubectl)" = brew ]
  [ -z "$(brew_changes)" ]
}

@test "package remove from every list offers the uninstall" {
  DOT_YES=true run cmd_package remove kubectl
  [ "$status" -eq 0 ]
  assert_fails package_list_entry_type "$WORK_LIST" kubectl
  assert_fails package_list_entry_type "$BASE_LIST" kubectl
  [ "$(brew_changes)" = 'uninstall --formula kubectl' ]
}

@test "package remove stops, without an uninstall, when a list cannot be rewritten" {
  cp "$BASE_LIST" "$DOT_TEST_TMP/before"
  print_package_list_without() {
    printf 'brew "half-written"\n'
    return 1
  }

  DOT_YES=true run cmd_package remove bat
  [ "$status" -eq 1 ]
  [[ "$output" == *"Failed to remove 'bat' from bundle; the file is unchanged"* ]] || false
  cmp -s "$BASE_LIST" "$DOT_TEST_TMP/before"
  [ -z "$(brew_changes)" ]
}

@test "package remove reports a package that no list has" {
  run cmd_package remove nope
  [ "$status" -eq 0 ]
  [[ "$output" == *"'nope' is not in any package list"* ]] || false
}

@test "package update for one list upgrades its outdated packages and skips missing ones" {
  outdated_formulas="bat kubectl"

  run cmd_package update all work
  [ "$status" -eq 0 ]
  [[ "$output" == *"brew package kind is not installed; skipping"* ]] || false
  [[ "$output" == *"Upgraded 1 package(s):"*"kubectl (brew)"* ]] || false
  # bat is outdated too, but it is not in the work list.
  [ "$(brew_changes)" = 'upgrade --formula kubectl' ]
}

@test "package update for one list reports a failed upgrade and still tries the rest" {
  outdated_formulas="bat kubectl"
  failing_brew_call='upgrade --formula bat'

  run cmd_package update all base
  [ "$status" -eq 1 ]
  [[ "$output" == *"Failed to upgrade 1 package(s):"*"bat (brew)"* ]] || false
  [ "$(brew_changes)" = $'upgrade --formula bat\nupgrade --formula kubectl' ]
}

@test "package update for one package upgrades it only when it is outdated and in the named list" {
  outdated_formulas="kubectl"

  run cmd_package update bat
  [ "$status" -eq 0 ]
  [[ "$output" == *"bat is already up to date"* ]] || false

  run cmd_package update bat work
  [ "$status" -eq 1 ]
  [[ "$output" == *"'bat' is not in the work list"* ]] || false

  run cmd_package update missing
  [ "$status" -eq 1 ]
  [[ "$output" == *"'missing' is not installed"* ]] || false
  [ -z "$(brew_changes)" ]

  run cmd_package update kubectl work
  [ "$status" -eq 0 ]
  [ "$(brew_changes)" = 'upgrade --formula kubectl' ]
}

@test "package rejects unknown subcommands and lists" {
  run cmd_package frobnicate
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown package subcommand: frobnicate"* ]] || false

  run cmd_package list everything
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown package list 'everything'"* ]] || false
}

# use_arch_pacman_stubs: act as Arch. pacman_as_root logs what would change the
# machine; pacman and checkupdates answer the read-only listings.
use_arch_pacman_stubs() {
  use_platform_for_test arch
  PACMAN_LIST="$DOT_PACKAGES_DIR/pacman"
  PACMAN_LOG="$DOT_TEST_TMP/pacman"
  printf 'bat\nfd\n' >"$PACMAN_LIST"
  : >"$PACMAN_LOG"
  pacman() {
    case "$*" in
      -Qq) printf 'bat\nfd\n' ;;
      *) return 2 ;;
    esac
  }
  # checkupdates (pacman-contrib) exits 2 when nothing is upgradable.
  checkupdates() { return 2; }
  fakeroot() { return 1; }
  pacman_as_root() { printf 'pacman %s\n' "$*" >>"$PACMAN_LOG"; }
}

@test "package add on Arch installs with pacman, then adds the package to packages/pacman" {
  use_arch_pacman_stubs

  run cmd_package add github-cli
  [ "$status" -eq 0 ]
  [ "$(<"$PACMAN_LOG")" = 'pacman -S --needed --noconfirm github-cli' ]
  [ "$(<"$PACMAN_LIST")" = $'bat\nfd\ngithub-cli' ]
  [ -z "$(brew_changes)" ]
}

@test "Arch upgrades a list in one transaction without installing missing targets" {
  use_arch_pacman_stubs
  printf 'missing\n' >>"$PACMAN_LIST"
  checkupdates() { printf 'bat 1 -> 2\nfd 1 -> 2\nmissing 1 -> 2\n'; }
  run cmd_package update all base
  [ "$status" -eq 0 ]
  output_has "missing is not installed" "full system upgrade"
  [ "$(<"$PACMAN_LOG")" = 'pacman -Syu --needed --noconfirm bat fd' ]
}

@test "package update on Arch upgrades nothing when checkupdates names no update" {
  use_arch_pacman_stubs

  run cmd_package update all base
  [ "$status" -eq 0 ]
  output_has "Every package in the base list is up to date"
  [ ! -s "$PACMAN_LOG" ]

  run cmd_package update
  [ "$status" -eq 0 ]
  output_has "All installed pacman packages are up to date"
  [ ! -s "$PACMAN_LOG" ]
}

@test "package update NAME on Arch upgrades the whole system only when checkupdates names it" {
  use_arch_pacman_stubs

  run cmd_package update bat
  [ "$status" -eq 0 ]
  output_has "bat is already up to date"
  [ ! -s "$PACMAN_LOG" ]

  checkupdates() {
    printf 'bat 0.25.0-1 -> 0.26.0-1\n'
    return 0
  }
  run cmd_package update bat
  [ "$status" -eq 0 ]
  output_has "Upgraded bat"
  [ "$(<"$PACMAN_LOG")" = 'pacman -Syu --needed --noconfirm bat' ]
}
