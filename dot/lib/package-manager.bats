#!/usr/bin/env bats
# shellcheck disable=SC2329 # the package manager calls the Homebrew stubs indirectly

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
}

teardown() {
  cleanup_dot_test
}

@test "install_package_list shows individual installer errors and records failures" {
  local brewfile="$DOT_PACKAGES_DIR/bundle"
  printf 'brew "bat"\ncask "slack"\n' >"$brewfile"
  brew() {
    [ "$HOMEBREW_NO_INSTALL_CLEANUP" = 1 ] || return 1
    [ "$HOMEBREW_NO_AUTOREMOVE" = 1 ] || return 1
    case "$*" in
      "bundle --file=$brewfile") return 1 ;;
      'install --formula bat') return 0 ;;
      'install --cask slack')
        printf 'Error: app already exists\n' >&2
        return 1
        ;;
      *) return 1 ;;
    esac
  }

  run install_package_list "$brewfile"

  [ "$status" -eq 0 ]
  [[ "$output" == *'Error: app already exists'* ]]
  [[ "$output" == *'Failed to install cask package: slack'* ]]
  install_package_list "$brewfile"
  [ "${#DOT_FAILED_PACKAGES[@]}" -eq 1 ]
  [ "${DOT_FAILED_PACKAGES[0]}" = 'cask:slack' ]
}

@test "save_failed_packages publishes one sorted record and leaves earlier records alone" {
  local old_record="$FAILED_PACKAGES_DIR/old.txt"
  mkdir -p "$FAILED_PACKAGES_DIR"
  printf 'brew:old\n' >"$old_record"
  DOT_FAILED_PACKAGES=('cask:slack' 'brew:bat' 'cask:slack')

  run save_failed_packages

  [ "$status" -eq 0 ]
  [ "$(<"$old_record")" = 'brew:old' ]
  local records=("$FAILED_PACKAGES_DIR"/failed-*.txt)
  [ "${#records[@]}" -eq 1 ]
  [ "$(<"${records[0]}")" = $'brew:bat\ncask:slack' ]
}

@test "save_failed_packages does not publish partial output when the write fails" {
  DOT_FAILED_PACKAGES=('brew:bat' 'cask:slack')
  sort() {
    printf 'brew:bat\n'
    return 1
  }

  run save_failed_packages

  [ "$status" -eq 1 ]
  [[ "$output" == *'Failed to save failed package record:'* ]]
  [ -z "$(find "$FAILED_PACKAGES_DIR" -type f)" ]
}

@test "packages update upgrades all outdated packages without installing from a Brewfile" {
  local brew_log="$DOT_TEST_TMP/brew"
  printf 'brew "new-package"\n' >"$DOT_PACKAGES_DIR/bundle"
  homebrew_require() { return 0; }
  brew() {
    printf '%s\n' "$*" >>"$brew_log"
    case "$*" in
      update) return 0 ;;
      outdated) printf 'unlisted-package\n' ;;
      'upgrade --yes')
        [ "$HOMEBREW_NO_INSTALL_CLEANUP" = 1 ] && [ "$HOMEBREW_NO_AUTOREMOVE" = 1 ]
        ;;
      *) return 1 ;;
    esac
  }

  run component_packages_update

  [ "$status" -eq 0 ]
  [ "$(<"$brew_log")" = $'update\noutdated\nupgrade --yes' ]
  [[ "$output" == *'Installed Homebrew packages are up to date'* ]]
  [[ "$output" == *"Run 'dot init --only packages' to install new Brewfile entries."* ]]
}

@test "packages doctor tells the user to install missing packages rather than upgrade" {
  printf 'brew "new-package"\n' >"$DOT_PACKAGES_DIR/bundle"
  homebrew_require() { return 0; }
  brew() {
    [ "$*" = 'list --formula -1' ] || return 1
    printf 'installed-package\n'
  }

  run cmd_doctor --only packages

  [ "$status" -eq 0 ]
  [[ "$output" == *'brew new-package'* ]]
  [[ "$output" == *"Run 'dot init --only packages' to install missing packages. 'dot update' only upgrades installed packages."* ]]
}
