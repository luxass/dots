#!/usr/bin/env bats
# shellcheck disable=SC2329 # the desktop release function calls this stub

setup() {
  load "../../../tests/test-helpers"
  use_temporary_home
  # shellcheck source=desktop-releases.sh
  source "$DOT_TEST_ROOT/platforms/linux/pacman/desktop-releases.sh"
  RELEASE_STATUS=0
}

teardown() {
  cleanup_dot_test
}

arch_apps_release() {
  printf '%s\n' "$@"
  return "$RELEASE_STATUS"
}

@test "Arch installs Microsoft VS Code, Anomaly Hex, and Yaak Beta from the publishers" {
  run arch_apps_desktop_releases install
  [ "$status" -eq 0 ]
  output_has $'install\ncode\n1.151.1\nhttps://vscode.download.prss.microsoft.com/' 'VSCode-linux-x64/bin/code'
  output_has $'install\nhex\n3.9.1\nhttps://github.com/anomalyco/hex/' $'raw\nhex'
  output_has $'install\nyaak\n2026.10.0-beta.4\nhttps://github.com/mountain-loop/yaak/' $'appimage\nyaak'
}

@test "Arch desktop doctor checks the same releases without requesting installation" {
  run arch_apps_desktop_releases check
  [ "$status" -eq 0 ]
  output_has $'check\ncode' $'check\nhex' $'check\nyaak'
  output_lacks $'install\n'
}

@test "one failed desktop release does not skip the remaining releases" {
  RELEASE_STATUS=1
  mkdir -p "$HOME/.local/bin"
  printf '%s\n' 'existing code' >"$HOME/.local/bin/code"

  run arch_apps_desktop_releases install
  [ "$status" -eq 1 ]
  output_has $'install\ncode' $'install\nhex' $'install\nyaak'
  [ "$(<"$HOME/.local/bin/code")" = 'existing code' ]
  [ ! -e "$XDG_DATA_HOME" ]
}
