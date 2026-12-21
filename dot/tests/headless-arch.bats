#!/usr/bin/env bats
# headless-arch: the shared headless-common.bash snapshot (which
# headless-ubuntu.bats tests), the script it sends the container, and when it
# turns off pacman's sandbox. A stub docker runs no container.
# shellcheck disable=SC2329 # arch_main and the checks call the stubs

setup() {
  load "test-helpers"
  use_temporary_home
}

teardown() {
  cleanup_dot_test
}

@test "sourcing headless-arch defines its functions and runs nothing" {
  docker() { printf 'docker ran\n' >"$DOT_TEST_TMP/docker"; }
  # shellcheck source=headless-arch
  source "$DOT_TEST_ROOT/tests/headless-arch"

  declare -F arch_main >/dev/null
  declare -F arch_container_main >/dev/null
  [ ! -e "$DOT_TEST_TMP/docker" ]
}

@test "headless-arch sends the container the same snapshot as headless-ubuntu" {
  # shellcheck source=headless-ubuntu
  source "$DOT_TEST_ROOT/tests/headless-ubuntu"
  local ubuntu_snapshot
  ubuntu_snapshot="$(declare -f snapshot_paths snapshot_archive commit_snapshot run_as_tester)"

  # shellcheck source=headless-arch
  source "$DOT_TEST_ROOT/tests/headless-arch"
  [ "$(declare -f snapshot_paths snapshot_archive commit_snapshot run_as_tester)" = "$ubuntu_snapshot" ]
}

@test "the container sends every function it calls" {
  local sent
  # shellcheck source=headless-arch
  source "$DOT_TEST_ROOT/tests/headless-arch"
  sent="$(declare -f arch_main)"

  for name in arch_container_main commit_snapshot check_starship_cache check_shell_tools check_arch_commands run_as_tester; do
    [[ "$sent" == *"declare -f "*"$name"*"; arch_container_main"* ]] || false
  done
}

# use_docker_stub SERVER_ARCH: a docker that reports SERVER_ARCH and saves the
# script a container would run to $DOT_TEST_TMP/script, so arch_main runs no container.
use_docker_stub() {
  DOCKER_SERVER_ARCH="$1"
  docker() {
    case "$1" in
      version) printf '%s\n' "$DOCKER_SERVER_ARCH" ;;
      run)
        printf '%s\n' "${@: -1}" >"$DOT_TEST_TMP/script"
        cat >/dev/null
        ;;
    esac
  }
  snapshot_archive() { :; }
}

@test "pacman's sandbox stays on for a native x86_64 Docker host and goes off under emulation" {
  # shellcheck source=headless-arch
  source "$DOT_TEST_ROOT/tests/headless-arch"

  use_docker_stub amd64
  run arch_main
  [ "$status" -eq 0 ]
  output_lacks "emulated"
  [[ "$(<"$DOT_TEST_TMP/script")" == "HEADLESS_TEST_NAME=headless-arch; HEADLESS_ARCH_EMULATED=0; "* ]] || false

  use_docker_stub arm64
  run arch_main
  [ "$status" -eq 0 ]
  output_has "(linux/amd64, emulated)"
  [[ "$(<"$DOT_TEST_TMP/script")" == "HEADLESS_TEST_NAME=headless-arch; HEADLESS_ARCH_EMULATED=1; "* ]] || false
}

@test "the shared Starship check names the script that started the container" {
  # shellcheck source=headless-arch
  source "$DOT_TEST_ROOT/tests/headless-arch"
  HEADLESS_TEST_NAME=headless-arch
  run_as_tester() { printf 'fish: warning\n' >&2; }

  run check_starship_cache
  [ "$status" -eq 1 ]
  [[ "$output" == "headless-arch: an interactive Fish exited with status 0 and printed:"* ]] || false
}
