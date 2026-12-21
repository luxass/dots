#!/usr/bin/env bats
# The shared test helpers, and the rules every test file must follow so that
# its assertions can fail on Bash 3.2 (see "Assertions" in test-helpers.bash).

setup() {
  load "test-helpers"
  use_temporary_home
}

teardown() {
  cleanup_dot_test
}

# test_files: every bats file of dot, one per line.
test_files() {
  printf '%s\n' "$DOT_TEST_ROOT"/lib/*.bats "$DOT_TEST_ROOT"/lib/components/*.bats \
    "$DOT_TEST_ROOT"/commands/*.bats "$DOT_TEST_ROOT"/tests/*.bats "$DOT_TEST_ROOT"/platforms/macos/*.bats "$DOT_TEST_ROOT"/platforms/linux/*/*.bats
}

# test_lines_matching REGEX FILE...: print "FILE:LINE: TEXT" for each line
# inside a @test block of the files that matches the awk REGEX.
test_lines_matching() {
  local pattern="$1"
  shift
  awk -v pattern="$pattern" '
    /^@test ".*" [{]$/ { in_test = 1; next }
    in_test && /^[}]$/ { in_test = 0 }
    in_test && $0 ~ pattern { print FILENAME ":" FNR ": " $0 }
  ' "$@"
}

# The awk patterns for the two forms that cannot fail a test.
BARE_DOUBLE_BRACKET='^[[:space:]]*[[][[] .* []][]]$'
JOINED_WITH_AND='^[[:space:]]*[[] .* []] && [[]'

@test "every [[ ]] assertion ends with || false, because Bash 3.2 ignores a bare one" {
  local bare
  # shellcheck disable=SC2046 # one word per file
  bare="$(test_lines_matching "$BARE_DOUBLE_BRACKET" $(test_files))"
  [ -z "$bare" ] || {
    printf 'add "|| false" (or use output_has):\n%s\n' "$bare"
    return 1
  }
}

@test "no test joins two assertions with &&, because a false first half never fails" {
  local chains
  # shellcheck disable=SC2046 # one word per file
  chains="$(test_lines_matching "$JOINED_WITH_AND" $(test_files))"
  [ -z "$chains" ] || {
    printf 'put each assertion on its own line:\n%s\n' "$chains"
    return 1
  }
}

@test "the scan finds both forms inside a test and ignores helper functions and conditions" {
  local sample="$DOT_TEST_TMP/sample.bats"
  local joined='[ -d one ] && [ -d two ]'
  # Written with printf, so this file holds none of these lines itself.
  # shellcheck disable=SC2016 # the sample holds literal $ references
  printf '%s\n' \
    'is_ready() {' \
    '  [[ "$state" == ready ]]' \
    '}' \
    '' \
    '@test "sample" {' \
    '  [[ "$output" == *"bare"* ]]' \
    '  [[ "$output" == *"guarded"* ]] || false' \
    "  $joined" \
    '  if [[ "$output" == condition ]]; then' \
    '    true' \
    '  fi' \
    '}' >"$sample"

  run test_lines_matching "$BARE_DOUBLE_BRACKET" "$sample"
  [ "$output" = "$sample:6:   [[ \"\$output\" == *\"bare\"* ]]" ]

  run test_lines_matching "$JOINED_WITH_AND" "$sample"
  [ "$output" = "$sample:8:   $joined" ]
}

@test "assert_fails passes for a failing command and fails for a passing one" {
  assert_fails false
  run assert_fails true
  [ "$status" -eq 1 ]
  [ "$output" = "expected to fail: true" ]
}

@test "output_has needs every text in order, and output_lacks needs the text to be absent" {
  output=$'first line\nsecond line'

  output_has "first" "second"
  output_lacks "third"

  run output_has "second" "first"
  [ "$status" -eq 1 ]
  run output_has "third"
  [ "$status" -eq 1 ]
  output_has "expected output to have: third"
  output=$'first line\nsecond line'
  run output_lacks "second"
  [ "$status" -eq 1 ]
}

@test "use_temporary_home moves HOME and every XDG directory under one temporary directory" {
  local directory
  for directory in "$HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$DOT_PACKAGES_DIR"; do
    [ "${directory#"$DOT_TEST_TMP"/}" != "$directory" ]
  done
  [ -z "${PNPM_HOME:-}" ]
}

@test "unset_git_repository_environment forgets the variables a Git hook sets" {
  export GIT_DIR=/somewhere/.git GIT_WORK_TREE=/somewhere GIT_INDEX_FILE=/somewhere/.git/index

  unset_git_repository_environment

  [ -z "${GIT_DIR:-}" ]
  [ -z "${GIT_WORK_TREE:-}" ]
  [ -z "${GIT_INDEX_FILE:-}" ]
}
