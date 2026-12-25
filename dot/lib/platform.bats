#!/usr/bin/env bats
# Platform detection from a fake kernel name and os-release file.

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  OS_RELEASE="$DOT_TEST_TMP/os-release"
}

teardown() {
  cleanup_dot_test
}

@test "macOS uses Homebrew" {
  detect_platform Darwin "$OS_RELEASE"
  [ "$DOT_OS" = darwin ]
  [ "$DOT_PACKAGE_MANAGER" = brew ]
  [ -z "$DOT_DISTRO" ]
}

@test "Ubuntu and Debian derivatives use apt" {
  printf 'NAME="Ubuntu"\nID=ubuntu\nID_LIKE=debian\n' >"$OS_RELEASE"
  detect_platform Linux "$OS_RELEASE"
  [ "$DOT_OS" = linux ]
  [ "$DOT_DISTRO" = ubuntu ]
  [ "$DOT_PACKAGE_MANAGER" = apt ]

  printf 'ID=pop\nID_LIKE="ubuntu debian"\n' >"$OS_RELEASE"
  detect_platform Linux "$OS_RELEASE"
  [ "$DOT_DISTRO" = pop ]
  [ "$DOT_PACKAGE_MANAGER" = apt ]
}

@test "Arch Linux and its derivatives, such as EndeavourOS, use pacman" {
  printf 'NAME="Arch Linux"\nID=arch\n' >"$OS_RELEASE"
  detect_platform Linux "$OS_RELEASE"
  [ "$DOT_OS" = linux ]
  [ "$DOT_DISTRO" = arch ]
  [ "$DOT_PACKAGE_MANAGER" = pacman ]

  printf 'NAME="EndeavourOS"\nID="endeavouros"\nID_LIKE="arch"\n' >"$OS_RELEASE"
  detect_platform Linux "$OS_RELEASE"
  [ "$DOT_DISTRO" = endeavouros ]
  [ "$DOT_PACKAGE_MANAGER" = pacman ]
}

@test "other Linux distributions and kernels have no package manager" {
  printf 'ID=fedora\n' >"$OS_RELEASE"
  detect_platform Linux "$OS_RELEASE"
  [ "$DOT_OS" = linux ]
  [ -z "$DOT_PACKAGE_MANAGER" ]

  detect_platform FreeBSD "$OS_RELEASE"
  [ "$DOT_OS" = unknown ]
  [ -z "$DOT_PACKAGE_MANAGER" ]
}

@test "os-release is read, never run" {
  # shellcheck disable=SC2016 # the file must not expand this
  printf 'ID=$(touch %s)\n' "$DOT_TEST_TMP/ran" >"$OS_RELEASE"
  detect_platform Linux "$OS_RELEASE"
  [ ! -e "$DOT_TEST_TMP/ran" ]
  [ -z "$DOT_PACKAGE_MANAGER" ]
}

@test "components for another OS are never selected" {
  reset_components_for_test
  define_component stub_all optional "All"
  define_component stub_mac optional "Mac" darwin
  define_component stub_linux optional "Linux" linux
  define_component stub_arch optional "Arch" pacman

  use_platform_for_test darwin
  select_components "" ""
  component_is_selected stub_all
  component_is_selected stub_mac
  assert_fails component_is_selected stub_linux
  assert_fails component_is_selected stub_arch

  use_platform_for_test ubuntu
  run select_components stub_mac ""
  [ "$status" -eq 0 ]
  [[ "$output" == *"Component stub_mac runs only on darwin"* ]] || false
  select_components stub_mac,stub_linux ""
  assert_fails component_is_selected stub_mac
  component_is_selected stub_linux
  assert_fails component_runs_here stub_arch

  use_platform_for_test arch
  select_components "" ""
  component_is_selected stub_linux
  component_is_selected stub_arch
}

@test "define_component rejects an unknown OS" {
  run define_component stub_bad optional "Bad" windows
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid OS 'windows'"* ]] || false
}

@test "the tracked apt list parses with no invalid names" {
  local entries
  entries="$(read_package_list "$DOTFILES_DIR/packages/apt" 2>&1)"
  [[ "$entries" != *"Ignoring"* ]] || false
  [ "$(cut -f 1 <<<"$entries" | sort -u)" = apt ]
}

@test "the tracked pacman list parses with no invalid names" {
  local entries
  entries="$(read_package_list "$DOTFILES_DIR/packages/pacman" 2>&1)"
  [[ "$entries" != *"Ignoring"* ]] || false
  [ "$(cut -f 1 <<<"$entries" | sort -u)" = pacman ]
  # pacman provides what linux_extras installs on Debian and Ubuntu, and checkupdates.
  local name
  for name in starship mise uv pacman-contrib; do
    grep -qxF $'pacman\t'"$name" <<<"$entries"
  done
}

@test "the devbox sfw wrapper keeps an sfw function that already exists" {
  # shellcheck disable=SC2329 # sourcing platform.sh calls these stubs.
  uname() { printf 'Linux\n'; }
  # shellcheck disable=SC2329
  id() {
    case "$1" in
      -un) printf 'dev\n' ;;
      -nG) printf 'dev egress-direct\n' ;;
    esac
  }
  unset -f sfw
  # shellcheck source=platform.sh
  source "$DOT_TEST_ROOT/lib/platform.sh"
  declare -F sfw >/dev/null
  [[ "$(declare -f sfw)" == *"sg egress-direct"* ]] || false

  sfw() { printf 'stub %s\n' "$*"; }
  # shellcheck source=platform.sh
  source "$DOT_TEST_ROOT/lib/platform.sh"
  [ "$(sfw pnpm install)" = "stub pnpm install" ]
}

@test "run_as_root uses sudo, but --no-root makes it fail without sudo" {
  local sudo_log="$DOT_TEST_TMP/sudo"
  id() { [ "$1" = -u ] && printf '1000\n'; }
  sudo() { printf '%s\n' "$*" >>"$sudo_log"; }

  run_as_root pacman -Syu --noconfirm
  [ "$(<"$sudo_log")" = 'pacman -Syu --noconfirm' ]

  : >"$sudo_log"
  DOT_NO_ROOT=true
  run run_as_root pacman -Syu --noconfirm
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Running 'pacman -Syu --noconfirm' needs root, and --no-root forbids sudo; do it as root first, or run dot without --no-root" ]
  [ ! -s "$sudo_log" ]
}

@test "--no-root changes nothing when dot already runs as root" {
  id() { [ "$1" = -u ] && printf '0\n'; }
  DOT_NO_ROOT=true

  run run_as_root printf 'ran as root\n'
  [ "$status" -eq 0 ]
  [ "$output" = 'ran as root' ]
}
