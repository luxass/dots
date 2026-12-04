#!/usr/bin/env bats
# shellcheck disable=SC2329 # retry-failed calls the Homebrew stubs indirectly

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  homebrew_require() { return 0; }

  mkdir -p "$FAILED_PACKAGES_DIR"
  FIRST_RECORD="$FAILED_PACKAGES_DIR/first.txt"
  SECOND_RECORD="$FAILED_PACKAGES_DIR/second.txt"
  INSTALL_LOG="$DOT_TEST_TMP/installs"
  printf 'brew:bat\ncask:slack\n' >"$FIRST_RECORD"
  printf 'cask:slack\n' >"$SECOND_RECORD"
}

teardown() {
  cleanup_dot_test
}

@test "retry-failed shows Homebrew errors and saves only the packages that still fail" {
  brew() {
    printf '%s\n' "$*" >>"$INSTALL_LOG"
    if [[ "$*" == 'install --cask slack' ]]; then
      printf 'Error: app already exists\n' >&2
      return 1
    fi
  }

  run cmd_retry_failed

  [ "$status" -eq 1 ]
  [[ "$output" == *'Error: app already exists'* ]] || false
  [[ "$output" == *'Retry complete: 1/2 packages installed'* ]] || false
  [ "$(<"$INSTALL_LOG")" = $'install --formula bat\ninstall --cask slack' ]
  [ ! -e "$FIRST_RECORD" ]
  [ ! -e "$SECOND_RECORD" ]
  local records=("$FAILED_PACKAGES_DIR"/*.txt)
  [ "${#records[@]}" -eq 1 ]
  [ "$(<"${records[0]}")" = 'cask:slack' ]
}

@test "retry-failed removes old records without a replacement when all packages install" {
  brew() { return 0; }

  run cmd_retry_failed

  [ "$status" -eq 0 ]
  [[ "$output" == *'All failed packages are now installed'* ]] || false
  [ -z "$(find "$FAILED_PACKAGES_DIR" -type f)" ]
}

@test "retry-failed leaves old records unchanged if it cannot publish the replacement" {
  brew() { return 1; }
  mv() { return 1; }

  run cmd_retry_failed

  [ "$status" -eq 1 ]
  [[ "$output" == *'Failed to save failed package record:'* ]] || false
  [ "$(<"$FIRST_RECORD")" = $'brew:bat\ncask:slack' ]
  [ "$(<"$SECOND_RECORD")" = 'cask:slack' ]
  [ -z "$(find "$FAILED_PACKAGES_DIR" -type f ! -path "$FIRST_RECORD" ! -path "$SECOND_RECORD")" ]
}

@test "retry-failed reports no records when the state directory does not exist" {
  rm -r "$STATE_DIR"
  homebrew_require() { return 1; }

  run cmd_retry_failed

  [ "$status" -eq 0 ]
  [[ "$output" == *'No failed packages recorded'* ]] || false
  [ ! -e "$STATE_DIR" ]
}

@test "retry-failed reports a blocked state directory instead of an empty queue" {
  rm -r "$STATE_DIR"
  touch "$STATE_DIR"

  run cmd_retry_failed

  [ "$status" -eq 1 ]
  [[ "$output" == *'Failed to list failed package records:'* ]] || false
}

@test "retry-failed does not use a partial listing when find fails" {
  find() {
    printf '%s\n' "$FIRST_RECORD"
    return 1
  }
  brew() { touch "$INSTALL_LOG"; }

  run cmd_retry_failed

  [ "$status" -eq 1 ]
  [[ "$output" == *'Failed to list failed package records:'* ]] || false
  [ ! -e "$INSTALL_LOG" ]
  [ -f "$FIRST_RECORD" ]
  [ -f "$SECOND_RECORD" ]
}

@test "retry-failed does not use partial entries when reading records fails" {
  sort() {
    printf 'brew:bat\n'
    return 1
  }
  brew() { touch "$INSTALL_LOG"; }

  run cmd_retry_failed

  [ "$status" -eq 1 ]
  [[ "$output" == *'Failed to read failed package records:'* ]] || false
  [ ! -e "$INSTALL_LOG" ]
  [ -f "$FIRST_RECORD" ]
  [ -f "$SECOND_RECORD" ]
}

@test "retry-failed keeps the replacement when old records cannot be removed" {
  brew() { return 1; }
  rm() {
    if [[ "${2:-}" == "$FIRST_RECORD" || "${2:-}" == "$SECOND_RECORD" ]]; then
      return 1
    fi
    command rm "$@"
  }

  run cmd_retry_failed

  [ "$status" -eq 1 ]
  [[ "$output" == *'Failed to remove old failed package records:'* ]] || false
  [ -f "$FIRST_RECORD" ]
  [ -f "$SECOND_RECORD" ]
  local replacements=("$FAILED_PACKAGES_DIR"/failed-*.txt)
  [ "$(<"${replacements[0]}")" = $'brew:bat\ncask:slack' ]
}
