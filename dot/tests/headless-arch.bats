#!/usr/bin/env bats
# headless-arch: it reuses headless-ubuntu's snapshot, which headless-ubuntu.bats
# tests. The container run itself needs Docker and is not part of these tests.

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

  for name in arch_container_main commit_snapshot check_starship_cache check_arch_commands run_as_tester; do
    [[ "$sent" == *"declare -f "*"$name"*"; arch_container_main"* ]] || false
  done
}
