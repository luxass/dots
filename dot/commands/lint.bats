#!/usr/bin/env bats
# dot lint: the mise trust check. A stub mise stands in for the real one.
# shellcheck disable=SC2329 # lint_mise_trusts_repo calls the mise stub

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
  [[ "$output" == *"check output"* ]]
  [[ "$output" == *"Pi package checks failed"* ]]
}

@test "lint_pi_packages skips with a warning when dependencies are not installed" {
  stub_pnpm 1
  pi_dependencies_present() { return 1; }

  run lint_pi_packages
  [ "$status" -eq 0 ]
  [[ "$output" == *"dot init --only pi"* ]]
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
