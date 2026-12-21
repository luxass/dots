#!/usr/bin/env bats
# linux_extras: which tools it installs on each package manager, release
# lookups, and copies left in ~/.local/bin. Installers, curl, and the tools
# are stubs, so nothing reaches the network.
# shellcheck disable=SC2329 # the component calls the stubs
# shellcheck disable=SC2088 # pretty_path prints a literal ~, which the tests expect

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  use_platform_for_test ubuntu
}

teardown() {
  cleanup_dot_test
}

# stub_release_response: curl prints a release with tag_name first, then a body
# larger than a pipe buffer, like GitHub's JSON with its asset list.
stub_release_response() {
  curl() {
    printf '{\n  "tag_name": "v1.24.0",\n  "name": "v1.24.0",\n'
    head -c 300000 /dev/zero | tr '\0' 'x'
    printf '\n  "tag_name": "v0.0.1"\n}\n'
  }
}

@test "starship_latest_version prints the first tag without v and succeeds under pipefail" {
  stub_release_response

  set -o pipefail
  run starship_latest_version
  set +o pipefail
  [ "$status" -eq 0 ]
  [ "$output" = 1.24.0 ]
}

@test "starship_latest_version fails when the download fails" {
  curl() { return 22; }

  set -o pipefail
  run starship_latest_version
  set +o pipefail
  [ "$status" -ne 0 ]
  [ -z "$output" ]
}

# use_linux_extras_stubs: installers, the credential helper, and the tools'
# self-updates log to LINUX_EXTRAS_LOG instead of running. Every tool is
# missing from PATH unless a test puts a copy in ~/.local/bin.
use_linux_extras_stubs() {
  LINUX_EXTRAS_LOG="$DOT_TEST_TMP/linux-extras.log"
  : >"$LINUX_EXTRAS_LOG"
  linux_extras_run_installer() { printf 'installer %s\n' "$1" >>"$LINUX_EXTRAS_LOG"; }
  linux_extras_install_credential_helper() { printf 'credential helper\n' >>"$LINUX_EXTRAS_LOG"; }
  linux_extras_credential_helper_version() { printf '%s\n' "$GIT_CREDENTIAL_GITHUB_APP_VERSION"; }
  linux_extras_tool_path() {
    if [[ -x "$LINUX_EXTRAS_BIN_DIR/$1" ]]; then
      printf '%s\n' "$LINUX_EXTRAS_BIN_DIR/$1"
    fi
  }
  command_exists() { return 0; }
  mise() { printf 'mise %s\n' "$*" >>"$LINUX_EXTRAS_LOG"; }
  uv() { printf 'uv %s\n' "$*" >>"$LINUX_EXTRAS_LOG"; }
  starship_latest_version() { return 1; }
}

# make_local_bin_copy NAME: an executable NAME in ~/.local/bin, as an installer leaves it.
make_local_bin_copy() {
  mkdir -p "$LINUX_EXTRAS_BIN_DIR"
  printf '#!/bin/sh\n' >"$LINUX_EXTRAS_BIN_DIR/$1"
  chmod +x "$LINUX_EXTRAS_BIN_DIR/$1"
}

@test "on Ubuntu, install runs the installer of each missing tool, then installs the credential helper" {
  use_linux_extras_stubs

  run component_linux_extras_install
  [ "$status" -eq 0 ]
  [ "$(<"$LINUX_EXTRAS_LOG")" = $'installer starship\ninstaller mise\ninstaller uv\ncredential helper' ]
}

@test "on Arch, install, update, and check leave starship, mise, and uv to pacman" {
  use_platform_for_test arch
  use_linux_extras_stubs

  run component_linux_extras_install
  [ "$status" -eq 0 ]
  run component_linux_extras_update
  [ "$status" -eq 0 ]
  [ "$(<"$LINUX_EXTRAS_LOG")" = $'credential helper\ncredential helper' ]

  run component_linux_extras_check
  [ "$status" -eq 0 ]
  output_has "git-credential-github-app $GIT_CREDENTIAL_GITHUB_APP_VERSION"
  output_lacks "missing"
  output_lacks "⚠"
}

@test "on Arch, a copy in ~/.local/bin gets a warning, stays in place, and is never self-updated" {
  use_platform_for_test arch
  use_linux_extras_stubs
  make_local_bin_copy starship
  make_local_bin_copy mise
  make_local_bin_copy uvx

  run component_linux_extras_check
  [ "$status" -eq 0 ]
  output_has "~/.local/bin/starship comes before pacman's starship on PATH" "rm ~/.local/bin/starship"
  output_has "~/.local/bin/mise comes before pacman's mise on PATH"
  output_has "~/.local/bin/uvx comes before pacman's uvx on PATH"
  output_lacks "pacman's uv on PATH"

  run component_linux_extras_update
  [ "$status" -eq 0 ]
  output_has "~/.local/bin/mise comes before pacman's mise on PATH"
  [ "$(<"$LINUX_EXTRAS_LOG")" = 'credential helper' ]

  [ -x "$LINUX_EXTRAS_BIN_DIR/starship" ]
  [ -x "$LINUX_EXTRAS_BIN_DIR/mise" ]
  [ -x "$LINUX_EXTRAS_BIN_DIR/uvx" ]
}

@test "on Ubuntu, a copy in ~/.local/bin is the managed tool, with no warning" {
  use_linux_extras_stubs
  make_local_bin_copy mise

  run component_linux_extras_check
  output_has "mise (~/.local/bin/mise)"
  output_lacks "comes before pacman's"
}
