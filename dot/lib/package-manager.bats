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
  [[ "$output" == *'Error: app already exists'* ]] || false
  [[ "$output" == *'Failed to install cask package: slack'* ]] || false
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
  # shellcheck disable=SC2030 # bats runs each test in its own subshell
  DOT_FAILED_PACKAGES=('brew:bat' 'cask:slack')
  sort() {
    printf 'brew:bat\n'
    return 1
  }

  run save_failed_packages

  [ "$status" -eq 1 ]
  [[ "$output" == *'Failed to save failed package record:'* ]] || false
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
        [[ "$HOMEBREW_NO_INSTALL_CLEANUP" == 1 && "$HOMEBREW_NO_AUTOREMOVE" == 1 ]] || return 1
        ;;
      *) return 1 ;;
    esac
  }

  run component_packages_update

  [ "$status" -eq 0 ]
  [ "$(<"$brew_log")" = $'update\noutdated\nupgrade --yes' ]
  [[ "$output" == *'Installed Homebrew packages are up to date'* ]] || false
  [[ "$output" == *"Run 'dot init --only packages' to install new package list entries."* ]] || false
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
  [[ "$output" == *'brew new-package'* ]] || false
  [[ "$output" == *"Run 'dot init --only packages' to install missing packages. 'dot update' only upgrades installed packages."* ]] || false
}

@test "packages doctor fails when the base package list is missing" {
  homebrew_require() { return 0; }
  brew() { return 1; }

  run component_packages_check
  [ "$status" -eq 1 ]
  output_has "Package list not found: "
  output_lacks "Every package"
}

@test "a failed dpkg-query fails the installed list, even without pipefail" {
  use_platform_for_test ubuntu
  dpkg-query() {
    printf 'ii bat\n'
    return 2
  }

  run package_installed_names apt
  [ "$status" -eq 1 ]
  [ -z "$output" ]
}

@test "apt installs a list in one batch through root, without prompts" {
  local apt_log="$DOT_TEST_TMP/apt"
  use_platform_for_test ubuntu
  printf 'bat\nfd-find\n' >"$DOT_PACKAGES_DIR/apt"
  run_as_root() { printf '%s\n' "$*" >>"$apt_log"; }

  install_package_list "$DOT_PACKAGES_DIR/apt"

  [ "$(<"$apt_log")" = 'env DEBIAN_FRONTEND=noninteractive apt-get install -y bat fd-find' ]
}

@test "apt retries one package at a time and records failures" {
  use_platform_for_test ubuntu
  printf 'bat\nmissing-package\n' >"$DOT_PACKAGES_DIR/apt"
  apt_get() {
    [ "$1 $2" = 'install -y' ] || return 1
    [[ "$#" -eq 3 && "$3" == bat ]] || return 1
  }

  install_package_list "$DOT_PACKAGES_DIR/apt"

  # shellcheck disable=SC2031 # bats runs each test in its own subshell
  [ "${DOT_FAILED_PACKAGES[*]}" = 'apt:missing-package' ]
}

@test "apt reports installed and upgradable packages" {
  use_platform_for_test ubuntu
  dpkg-query() { printf 'ii bat\nrc removed-package\nii fish\n'; }
  apt-get() {
    [ "$*" = '-s -o Debug::NoLocking=1 upgrade' ] || return 1
    printf 'Reading package lists...\nInst fish [3.7.0-1] (3.7.1-1 Ubuntu:24.04/noble-updates [amd64])\nConf fish (3.7.1-1)\n'
  }

  [ "$(package_installed_names apt)" = $'bat\nfish' ]
  [ "$(package_outdated_names apt)" = fish ]
  package_is_installed apt fish
  assert_fails package_is_installed apt removed-package
  package_is_outdated apt fish
  assert_fails package_is_outdated apt bat
}

@test "pacman installs a list in one batch through root, skipping packages that are up to date" {
  local pacman_log="$DOT_TEST_TMP/pacman"
  use_platform_for_test arch
  printf 'base-devel\nfd\n' >"$DOT_PACKAGES_DIR/pacman"
  run_as_root() { printf '%s\n' "$*" >>"$pacman_log"; }

  install_package_list "$DOT_PACKAGES_DIR/pacman"

  [ "$(<"$pacman_log")" = 'pacman -S --needed --noconfirm base-devel fd' ]
}

@test "pacman retries one package at a time and records failures" {
  use_platform_for_test arch
  printf 'bat\nmissing-package\n' >"$DOT_PACKAGES_DIR/pacman"
  pacman_as_root() {
    [ "$1 $2 $3" = '-S --needed --noconfirm' ] || return 1
    [[ "$#" -eq 4 && "$4" == bat ]] || return 1
  }

  install_package_list "$DOT_PACKAGES_DIR/pacman"

  # shellcheck disable=SC2031 # bats runs each test in its own subshell
  [ "${DOT_FAILED_PACKAGES[*]}" = 'pacman:missing-package' ]
}

@test "pacman reports installed and upgradable packages without root" {
  use_platform_for_test arch
  run_as_root() { return 1; }
  pacman() {
    case "$*" in
      -Qq) printf 'bat\nfish\n' ;;
      -Quq) printf 'fish\n' ;;
      *) return 1 ;;
    esac
  }

  [ "$(package_installed_names pacman)" = $'bat\nfish' ]
  [ "$(package_outdated_names pacman)" = fish ]
  package_is_installed pacman fish
  assert_fails package_is_installed pacman removed-package
  package_is_outdated pacman fish
  assert_fails package_is_outdated pacman bat
}

@test "pacman -Qu with nothing to upgrade is an empty list, not a failure" {
  use_platform_for_test arch
  # pacman -Qu exits 1 when no package is upgradable.
  pacman() { return 1; }

  run package_outdated_names pacman
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "a failed pacman -Qq fails the installed list" {
  use_platform_for_test arch
  pacman() {
    printf 'bat\n'
    return 1
  }

  run package_installed_names pacman
  [ "$status" -eq 1 ]
}

@test "pacman upgrades and uninstalls through root, and upgrades the whole system" {
  local pacman_log="$DOT_TEST_TMP/pacman"
  use_platform_for_test arch
  run_as_root() { printf '%s\n' "$*" >>"$pacman_log"; }

  package_upgrade pacman fish
  package_uninstall pacman fish

  [ "$(<"$pacman_log")" = $'pacman -Syu --needed --noconfirm fish\npacman -R --noconfirm fish' ]
}

@test "packages init on pacman upgrades the whole system before it installs" {
  local pacman_log="$DOT_TEST_TMP/pacman"
  use_platform_for_test arch
  printf 'bat\nfd\n' >"$DOT_PACKAGES_DIR/pacman"
  pacman() { return 0; }
  run_as_root() { printf '%s\n' "$*" >>"$pacman_log"; }

  run component_packages_install

  [ "$status" -eq 0 ]
  [ "$(<"$pacman_log")" = $'pacman -Syu --noconfirm\npacman -S --needed --noconfirm bat fd' ]
  output_has "Updating the pacman package index" "full system upgrade (pacman -Syu)" "All packages in pacman are installed"
}

@test "packages init on pacman installs nothing when the full upgrade fails" {
  local pacman_log="$DOT_TEST_TMP/pacman"
  use_platform_for_test arch
  printf 'bat\n' >"$DOT_PACKAGES_DIR/pacman"
  pacman() { return 0; }
  run_as_root() {
    printf '%s\n' "$*" >>"$pacman_log"
    return 1
  }

  run component_packages_install

  [ "$status" -eq 1 ]
  [ "$(<"$pacman_log")" = 'pacman -Syu --noconfirm' ]
  output_has "Failed to update the pacman package index"
}

@test "packages update on pacman runs one full upgrade" {
  local pacman_log="$DOT_TEST_TMP/pacman"
  use_platform_for_test arch
  pacman() {
    # After the full upgrade, nothing is upgradable: pacman -Qu exits 1.
    [ "$*" = -Quq ] || return 2
    return 1
  }
  run_as_root() { printf '%s\n' "$*" >>"$pacman_log"; }

  run component_packages_update

  [ "$status" -eq 0 ]
  [ "$(<"$pacman_log")" = 'pacman -Syu --noconfirm' ]
  output_has "All installed pacman packages are up to date"
}

@test "package_upgrade_all on pacman upgrades the whole system when the lists name an update" {
  local pacman_log="$DOT_TEST_TMP/pacman"
  use_platform_for_test arch
  pacman() { printf 'fish\n'; }
  run_as_root() { printf '%s\n' "$*" >>"$pacman_log"; }

  run package_upgrade_all

  [ "$status" -eq 0 ]
  [ "$(<"$pacman_log")" = 'pacman -Syu --noconfirm' ]
  output_has "Upgrading:" "fish"
}

@test "dot never runs pacman -Sy without -u, which is a partial upgrade" {
  # A pacman call whose -S flag group has y but no u, such as -Sy or -Syy.
  local partial='pacman(_as_root)? +-S[a-tv-z]*y[a-tv-z]*([^a-z]|$)' matches
  grep -qE "$partial" <<<'pacman_as_root -Sy --noconfirm'
  grep -qE "$partial" <<<'pacman -Syy'
  assert_fails grep -qE "$partial" <<<'pacman_as_root -Syu --noconfirm'

  matches="$(grep -rnE --include='*.sh' -e "$partial" "$DOT_TEST_ROOT/lib" "$DOT_TEST_ROOT/commands" || true)"
  matches+="$(grep -HnE -e "$partial" "$DOT_TEST_ROOT/tests/headless-arch" || true)"
  # Comments may name the forbidden command.
  matches="$(grep -vE '^[^:]+:[0-9]+:[[:space:]]*#' <<<"$matches" || true)"
  [ -z "$matches" ]
}
