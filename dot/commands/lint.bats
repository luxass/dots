#!/usr/bin/env bats
# dot lint: the mise trust check, the Fish syntax check, and the Pi package
# checks. Stub mise and pnpm commands stand in for the real ones.
# shellcheck disable=SC2329 # the lint functions call the stubs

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

# stub_mise SCRIPT: a mise that runs SCRIPT.
stub_mise() {
  printf '#!/bin/bash\n%s\n' "$1" >"$stub_bin/mise"
  chmod +x "$stub_bin/mise"
}

# run_strict SCRIPT: run SCRIPT in a new bash with dot loaded and set -euo pipefail.
run_strict() {
  run /bin/bash -c 'source "$1"; set -euo pipefail; eval "$2"' _ "$DOT_TEST_BIN" "$1"
}

# stub_pnpm EXIT: a pnpm that records its arguments and release-age exception
# in $DOT_TEST_TMP/pnpm-call, then exits EXIT.
stub_pnpm() {
  export PNPM_STUB_EXIT="$1" PNPM_STUB_LOG="$DOT_TEST_TMP/pnpm-call"
  cat >"$stub_bin/pnpm" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" "$PNPM_CONFIG_MINIMUM_RELEASE_AGE_EXCLUDE" >"$PNPM_STUB_LOG"
echo "check output"
exit "$PNPM_STUB_EXIT"
STUB
  chmod +x "$stub_bin/pnpm"
}

@test "lint_pi_packages runs the workspace check with the pinned Pi exception" {
  stub_pnpm 0
  pi_dependencies_present() { :; }

  run lint_pi_packages
  [ "$status" -eq 0 ]
  [ "$(sed -n 1p "$DOT_TEST_TMP/pnpm-call")" = "--dir $PI_PACKAGE_DIR run check" ]
  [ "$(sed -n '2,$p' "$DOT_TEST_TMP/pnpm-call")" = "$PI_MINIMUM_RELEASE_AGE_EXCLUDE" ]
}

@test "lint_pi_packages fails and shows the output when a check fails" {
  stub_pnpm 1
  pi_dependencies_present() { :; }

  run lint_pi_packages
  [ "$status" -ne 0 ]
  [[ "$output" == *"check output"* ]] || false
  [[ "$output" == *"Pi package checks failed"* ]] || false
}

@test "lint_pi_packages skips with a warning when dependencies are not installed" {
  stub_pnpm 1
  pi_dependencies_present() { return 1; }

  run lint_pi_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"dot init --only pi"* ]] || false
  [ ! -e "$DOT_TEST_TMP/pnpm-call" ]
}

@test "lint_mise_trusts_repo accepts a trusted repository" {
  stub_mise 'echo "~/dots: trusted"'
  lint_mise_trusts_repo
}

@test "lint_mise_trusts_repo rejects an untrusted repository and a failing mise" {
  stub_mise 'echo "~/dots: untrusted"'
  assert_fails lint_mise_trusts_repo

  stub_mise 'echo "~/dots: trusted"; exit 1'
  assert_fails lint_mise_trusts_repo
}

@test "lint_mise_trusts_repo still passes when mise writes more after the match" {
  stub_mise 'echo "~/dots: trusted"; head -c 300000 /dev/zero | tr "\0" "x"; echo'

  run_strict 'lint_mise_trusts_repo && echo trusted'
  [ "$status" -eq 0 ]
  [ "$output" = trusted ]
}

@test "lint_fish_syntax parses every Fish file and names the one with a syntax error" {
  command -v fish >/dev/null || skip "needs fish"
  local fish_dir="$DOT_TEST_TMP/fish"
  mkdir -p "$fish_dir/conf.d" "$fish_dir/functions"
  printf 'set -g fish_greeting\n' >"$fish_dir/config.fish"
  printf 'function hello\n  echo hello\nend\n' >"$fish_dir/functions/hello.fish"

  run lint_fish_syntax "$fish_dir"
  [ "$status" -eq 0 ]
  [[ "$output" == *"Fish files parse (2 files)"* ]] || false

  printf 'if true\n  echo unfinished\n' >"$fish_dir/conf.d/broken.fish"
  run lint_fish_syntax "$fish_dir"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Fish syntax error in "*"conf.d/broken.fish"* ]] || false
}

@test "the tracked Fish files parse" {
  command -v fish >/dev/null || skip "needs fish"
  lint_fish_syntax
}

@test "lint_bats runs every file on the system Bash and reports each one on its own" {
  # shellcheck disable=SC2016 # the stub expands these, not this test
  stub_mise 'shift 2; [ "${PATH%%:*}" = /bin ] || exit 1
    case "$2" in
      skips.bats) printf "1..2\nok 1 first\nok 2 second # skip needs fish\n" ;;
      *) printf "1..1\nok 1 only\n" ;;
    esac'

  run lint_bats one.bats skips.bats
  [ "$status" -eq 0 ]
  [[ "$output" == *"ok one.bats (1 tests)"* ]] || false
  [[ "$output" == *"ok skips.bats (2 tests)"$'\n'"ok 2 second # skip needs fish"* ]] || false
}

@test "lint_bats fails when one file fails and shows that file's full report" {
  # shellcheck disable=SC2016 # the stub expands these, not this test
  stub_mise 'shift 2
    case "$2" in
      bad.bats) printf "1..1\nnot ok 1 broken\n# detail\n"; exit 1 ;;
      *) printf "1..1\nok 1 fine\n" ;;
    esac'

  run lint_bats good.bats bad.bats also-good.bats
  [ "$status" -ne 0 ]
  [[ "$output" == *"not ok bad.bats"$'\n'"1..1"$'\n'"not ok 1 broken"$'\n'"# detail"* ]] || false
  [[ "$output" == *"ok good.bats (1 tests)"* ]] || false
  [[ "$output" == *"ok also-good.bats (1 tests)"* ]] || false
}
