#!/usr/bin/env bats
# shellcheck disable=SC2329 # the component calls the test stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  use_platform_for_test arch
  curl() { printf 'script\n' >"${@: -2:1}"; }
  run_as_root() {
    printf 'root installer invoked\n'
    touch "$DOT_TEST_TMP/chatgpt-installed"
  }
  chatgpt_arch_installed() { [[ -f "$DOT_TEST_TMP/chatgpt-installed" ]]; }
}

teardown() { cleanup_dot_test; }

@test "ChatGPT never runs the downloaded installer as root if its digest changed" {
  run chatgpt_arch_bootstrap
  [ "$status" -eq 1 ]
  output_has "OpenAI's ChatGPT installer changed"
  output_lacks "root installer invoked"
  [ ! -e "$DOT_TEST_TMP/chatgpt-installed" ]
}

@test "ChatGPT passes the verified installer to the root helper" {
  sha256_digest() { printf '%s  %s\n' "$CHATGPT_ARCH_INSTALLER_SHA256" "$1"; }
  run chatgpt_arch_bootstrap
  [ "$status" -eq 0 ]
  output_has "root installer invoked" "pacman manages its updates"
  [ -f "$DOT_TEST_TMP/chatgpt-installed" ]
}

@test "ChatGPT does not download an installer when root access is forbidden" {
  root_allowed() { return 1; }
  curl() {
    printf 'unexpected download\n'
    return 1
  }
  run component_chatgpt_install
  [ "$status" -eq 1 ]
  output_lacks "unexpected download" "root installer invoked"
}

@test "ChatGPT leaves an installed package to pacman" {
  touch "$DOT_TEST_TMP/chatgpt-installed"
  run component_chatgpt_install
  [ "$status" -eq 0 ]
  output_has "ChatGPT is installed"
  output_lacks "root installer invoked"
}
