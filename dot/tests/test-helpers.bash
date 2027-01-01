# shellcheck shell=bash
# Shared setup for dot's bats tests: load "<relative path>/tests/test-helpers".
# Sources dot/bin/dot (functions only, nothing runs) with a throwaway HOME,
# XDG directories, and packages directory, so tests never touch the real machine.

DOT_TEST_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DOT_TEST_BIN="$DOT_TEST_ROOT/bin/dot"

# use_temporary_home: point HOME, every XDG base directory (and so
# PNPM_HOME), and the packages directory at a new temporary directory,
# DOT_TEST_TMP. A shell that exports PNPM_HOME, XDG_CONFIG_HOME, or a tool's
# own configuration directory must not reach the real one.
use_temporary_home() {
  DOT_TEST_TMP="$(mktemp -d)"
  export HOME="$DOT_TEST_TMP/home"
  export XDG_STATE_HOME="$HOME/.local/state"
  export XDG_DATA_HOME="$HOME/.local/share"
  export XDG_CONFIG_HOME="$HOME/.config"
  export XDG_CACHE_HOME="$HOME/.cache"
  export DOT_PACKAGES_DIR="$DOT_TEST_TMP/packages"
  export NO_COLOR=1
  unset DOT_RUN_LOCK_DIR DOT_LIB_LOADED PNPM_HOME DOT_CALLER_PATH
  unset DOT_VERBOSE DOT_YES DOT_NO_ROOT GH_CONFIG_DIR PI_CODING_AGENT_DIR CARGO_HOME REX_BIN_DIR
  # No test may look at the real Cua Driver app.
  export DOT_CUA_DRIVER_APP="$DOT_TEST_TMP/Applications/CuaDriver.app"
  export DOT_TAILSCALE_APP="$DOT_TEST_TMP/Applications/Tailscale.app"
  mkdir -p "$HOME" "$DOT_PACKAGES_DIR"
}

# load_dot_for_test: a temporary HOME, then every dot function. Tests run as
# macOS unless they call use_platform_for_test, so they pass on any CI runner.
# A test that must export a DOT_* override before dot loads (such as
# DOT_GH_EXTENSIONS_FILE) calls use_temporary_home itself first.
load_dot_for_test() {
  [[ -n "${DOT_TEST_TMP:-}" ]] || use_temporary_home
  # shellcheck source=../bin/dot
  source "$DOT_TEST_BIN"
  use_platform_for_test darwin
}

# use_platform_for_test darwin|ubuntu|arch: pretend dot runs on this platform.
use_platform_for_test() {
  case "$1" in
    darwin)
      DOT_OS=darwin
      DOT_DISTRO=""
      DOT_PACKAGE_MANAGER=brew
      ;;
    ubuntu)
      DOT_OS=linux
      DOT_DISTRO=ubuntu
      DOT_PACKAGE_MANAGER=apt
      ;;
    arch)
      DOT_OS=linux
      DOT_DISTRO=arch
      DOT_PACKAGE_MANAGER=pacman
      ;;
    *)
      printf 'unknown test platform: %s\n' "$1"
      return 1
      ;;
  esac
}

# unset_git_repository_environment: forget GIT_DIR and the other variables Git
# sets for a hook. The pre-push hook runs these tests, and with them a
# `git -C fixture` would act on the dotfiles repository instead.
unset_git_repository_environment() {
  local git_var
  while IFS= read -r git_var; do
    unset "$git_var"
  done < <(git rev-parse --local-env-vars)
}

cleanup_dot_test() {
  if [[ -n "${DOT_TEST_TMP:-}" ]]; then
    rm -rf "$DOT_TEST_TMP"
  fi
}

# reset_components_for_test: forget the real components, so a test can define stubs:
#   reset_components_for_test
#   define_component stub_a required "Stub A"
#   component_stub_a_install() { ...; }
reset_components_for_test() {
  local name
  for name in ${DOT_COMPONENTS[@]+"${DOT_COMPONENTS[@]}"}; do
    unset -f "component_${name}_install" "component_${name}_update" "component_${name}_check"
    unset -f "component_${name}_pending" "component_${name}_finish" "component_${name}_finish_on_desktop"
    unset "DOT_COMPONENT_REQUIREMENT__$name" "DOT_COMPONENT_TITLE__$name" "DOT_COMPONENT_OS__$name"
  done
  DOT_COMPONENTS=()
  DOT_ONLY_COMPONENTS=""
  DOT_SKIP_COMPONENTS=""
}

# relative_path_to_root DIR: print one "../" per component of DIR, so that
# "$(relative_path_to_root DIR)${target#/}" is a relative link from DIR to target.
relative_path_to_root() {
  local dir="$1" up=""
  while [[ "$dir" != / ]]; do
    up+="../"
    dir="$(dirname "$dir")"
  done
  printf '%s\n' "$up"
}

# Assertions. bats fails a test when a command fails, through errexit, and
# errexit has gaps that make three forms useless as assertions:
#   ! command          never fails a test. Use assert_fails.
#   [[ ... ]]          fails a test on Bash 3.2 only as the last command. Add
#                      `|| false`, or use output_has and output_lacks.
#   [ a ] && [ b ]     never fails when the first half is false. Use two lines.
# dot/tests/test-helpers.bats checks every test file for the last two.

# assert_fails COMMAND...: fail the test when the command succeeds.
assert_fails() {
  if "$@"; then
    printf 'expected to fail: %s\n' "$*"
    return 1
  fi
}

# output_has TEXT...: the last `run` printed each TEXT, in this order.
output_has() {
  local rest="$output" text

  for text in "$@"; do
    if [[ "$rest" != *"$text"* ]]; then
      printf 'expected output to have: %s\nactual output:\n%s\n' "$text" "$output"
      return 1
    fi
    rest="${rest#*"$text"}"
  done
}

# output_lacks TEXT: the last `run` did not print TEXT.
output_lacks() {
  if [[ "$output" == *"$1"* ]]; then
    printf 'expected output not to have: %s\nactual output:\n%s\n' "$1" "$output"
    return 1
  fi
}
