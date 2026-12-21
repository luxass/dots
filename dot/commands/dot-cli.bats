#!/usr/bin/env bats
# The dot command line, run as a real process with set -euo pipefail.
# Only commands that change nothing: help, usage, components, and dry runs.

setup() {
  load "../tests/test-helpers"
  use_temporary_home
}

teardown() {
  cleanup_dot_test
}

@test "dot --version" {
  run "$DOT_TEST_BIN" --version
  [ "$status" -eq 0 ]
  [[ "$output" == "dot "* ]] || false
}

@test "dot with no command shows help listing every command" {
  run "$DOT_TEST_BIN"
  [ "$status" -eq 0 ]
  [[ "$output" == *"init "*"update "*"doctor "*"components "*"package "* ]] || false
}

@test "every listed command exists and has --help" {
  local summary name
  # shellcheck source=../bin/dot
  source "$DOT_TEST_BIN"
  for summary in "${DOT_COMMAND_SUMMARIES[@]}"; do
    name="${summary%%|*}"
    run "$DOT_TEST_BIN" "$name" --help
    [ "$status" -eq 0 ] || {
      echo "no help for $name"
      return 1
    }
    [[ "$output" == *"USAGE"* ]] || false
  done
}

@test "unknown commands and usage functions are not commands" {
  run "$DOT_TEST_BIN" bogus
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown command: bogus"* ]] || false

  run "$DOT_TEST_BIN" init-usage
  [ "$status" -eq 1 ]
}

@test "dot components --names prints the run order" {
  local expected
  run "$DOT_TEST_BIN" components --names
  [ "$status" -eq 0 ]
  expected="$(bash -c 'source "$1"; printf "%s\n" "${DOT_COMPONENT_ORDER[@]}"' _ "$DOT_TEST_BIN")"
  [ "$output" = "$expected" ]
}

@test "dot init --dry-run changes nothing" {
  run "$DOT_TEST_BIN" init --dry-run --only stow,skills
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would run component_stow_install"* ]] || false
  [[ "$output" == *"Would run component_skills_install"* ]] || false
  [ ! -e "$XDG_STATE_HOME/dot/run.lock" ]
  [ -z "$(find "$HOME" -type l)" ]
}

@test "an unknown component name fails before anything runs" {
  run "$DOT_TEST_BIN" update --only stow,nope --no-pull
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown component 'nope' in --only"* ]] || false
}

@test "an --only list without names fails instead of planning every component" {
  local arguments
  for arguments in "--only=," "--only=" "--only ,"; do
    # shellcheck disable=SC2086 # "--only ," is two arguments
    run "$DOT_TEST_BIN" update --dry-run --no-pull $arguments
    [ "$status" -eq 1 ]
    [[ "$output" == *"Option --only needs a comma-separated list of components"* ]] || false
    [[ "$output" != *"Would run"* ]] || false
  done
  [ ! -e "$XDG_STATE_HOME/dot/run.lock" ]
}

@test "unknown options fail with a pointer to the command's help" {
  run "$DOT_TEST_BIN" init --dry-run --frobnicate
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown init option: --frobnicate"* ]] || false
  [[ "$output" == *"Run 'dot init --help' for usage"* ]] || false
  [[ "$output" != *"Would run"* ]] || false

  run "$DOT_TEST_BIN" update --dry-run --only stow --pull
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown update option: --pull"* ]] || false
}

@test "the global -v, -y, and --no-root flags work before and after any command" {
  run "$DOT_TEST_BIN" -y components --names -v
  [ "$status" -eq 0 ]
  [[ "$output" == stow* || "$output" == *$'\nstow\n'* ]] || false

  run "$DOT_TEST_BIN" completions --yes --verbose --no-root
  [ "$status" -eq 0 ]

  run "$DOT_TEST_BIN" --no-root init --dry-run --only stow
  [ "$status" -eq 0 ]

  run "$DOT_TEST_BIN" init --dry-run --only stow --yes
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would run component_stow_install"* ]] || false

  run "$DOT_TEST_BIN" completions extra
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unexpected argument: extra"* ]] || false
}
