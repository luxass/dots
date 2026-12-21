#!/usr/bin/env bats
# Rust: rustup and curl are stubs that record every call, so nothing is
# downloaded or installed.
# shellcheck disable=SC2329 # the rust functions call the command stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  COMMAND_LOG="$DOT_TEST_TMP/commands"
  : >"$COMMAND_LOG"
  # What the stub rustup reports: whether it exists and has a default toolchain.
  rustup_installed=true
  default_toolchain=true

  # Replaces dot's command_exists, so it is defined after dot loads.
  command_exists() {
    if [[ "$1" == rustup ]]; then
      [[ "$rustup_installed" == true ]]
    else
      command -v "$1" >/dev/null 2>&1
    fi
  }
}

teardown() {
  cleanup_dot_test
}

rustup() {
  printf 'rustup %s\n' "$*" >>"$COMMAND_LOG"
  if [[ "$*" == default ]]; then
    [[ "$default_toolchain" == true ]] || {
      printf 'error: no default toolchain is configured\n' >&2
      return 1
    }
    printf 'stable-x86_64-unknown-linux-gnu (default)\n'
  fi
}

curl() {
  printf 'curl %s\n' "$*" >>"$COMMAND_LOG"
  return 22
}

@test "rust install on Arch Linux sets the stable toolchain when pacman's rustup has none" {
  use_platform_for_test arch
  default_toolchain=false

  run component_rust_install
  [ "$status" -eq 0 ]
  [[ "$output" == *"Installing the stable Rust toolchain"* ]] || false
  grep -qx 'rustup default stable' "$COMMAND_LOG"
  [ "$(grep -c '^curl' "$COMMAND_LOG")" -eq 0 ]
}

@test "rust install leaves an existing default toolchain alone" {
  use_platform_for_test arch

  run component_rust_install
  [ "$status" -eq 0 ]
  [ "$output" = "✓ rustup" ]
  [ "$(grep -cx 'rustup default stable' "$COMMAND_LOG")" -eq 0 ]
}

@test "rust install on Arch Linux never downloads rustup: it comes from packages/pacman" {
  use_platform_for_test arch
  rustup_installed=false

  run component_rust_install
  [ "$status" -eq 1 ]
  [[ "$output" == *"rustup is missing; it comes from packages/pacman"* ]] || false
  [ ! -s "$COMMAND_LOG" ]
}

@test "rust check warns about a missing default toolchain" {
  use_platform_for_test arch
  default_toolchain=false

  run component_rust_check
  [ "$status" -eq 0 ]
  [[ "$output" == *"rustup has no default toolchain; run 'dot init --only rust'"* ]] || false
}
