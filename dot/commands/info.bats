#!/usr/bin/env bats
# dot info: each runtime row shows the first line of a version command. Stub
# commands stand in for real tools, so the tests never depend on this machine.
# shellcheck disable=SC2329 # info_row calls the command stubs

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  stub_bin="$DOT_TEST_TMP/bin"
  mkdir -p "$stub_bin"
  PATH="$stub_bin:$PATH"
}

teardown() {
  cleanup_dot_test
}

# run_strict SCRIPT: run SCRIPT in a new bash with dot loaded and set -euo pipefail,
# like dot/bin/dot. A function under bats' run would not show errexit exits.
run_strict() {
  run /bin/bash -c 'source "$1"; set -euo pipefail; eval "$2"' _ "$DOT_TEST_BIN" "$1"
}

# make_stub NAME SCRIPT: an executable NAME in the stub folder that runs SCRIPT.
make_stub() {
  printf '#!/bin/bash\n%s\n' "$2" >"$stub_bin/$1"
  chmod +x "$stub_bin/$1"
}

@test "info_row prints only the first output line" {
  make_stub tool-a 'printf "tool 1.2.3\nsecond line\n"'

  run info_row Tool tool-a --version
  [ "$status" -eq 0 ]
  [[ "$output" == *"Tool"*"tool 1.2.3"* ]] || false
  [[ "$output" != *"second line"* ]] || false
}

@test "info_row keeps going when the version command fails, under set -e and pipefail" {
  make_stub tool-b 'echo "tool 9.9"; exit 1'
  make_stub tool-c 'exit 3'

  # Run like dot/bin/dot does: errexit and pipefail on, and a row after the failures.
  run_strict 'info_row B tool-b; info_row C tool-c; echo after'
  [ "$status" -eq 0 ]
  [[ "$output" == *"tool 9.9"* ]] || false
  [[ "$output" == *"no version output"* ]] || false
  [[ "$output" == *"after"* ]] || false
}

@test "info_row does not fail when the command writes more than a pipe buffer" {
  make_stub tool-d 'echo "tool 2.0"; head -c 300000 /dev/zero | tr "\0" "x"; echo'

  run_strict 'info_row D tool-d; echo after'
  [ "$status" -eq 0 ]
  [[ "$output" == *"tool 2.0"* ]] || false
  [[ "$output" == *"after"* ]] || false
}
