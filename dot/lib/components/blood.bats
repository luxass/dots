#!/usr/bin/env bats
# Blood: curl is a stub that writes a fake installer. The fake installer records its
# arguments and puts a fake blood in the temporary ~/.blood/bin.
# shellcheck disable=SC2329 # blood functions call the command stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  use_platform_for_test ubuntu
  export TMPDIR="$DOT_TEST_TMP/tmp"
  mkdir -p "$TMPDIR"
  installer_log="$DOT_TEST_TMP/installer-args"
  blood_log="$DOT_TEST_TMP/blood-args"
  blood_status=0
  export installer_log blood_log blood_status
}

teardown() {
  cleanup_dot_test
}

# stub_blood_download: curl writes an installer that creates a fake blood.
stub_blood_download() {
  curl() {
    local output=""
    while [[ "$#" -gt 0 ]]; do
      if [[ "$1" == -o ]]; then
        output="$2"
        shift
      fi
      shift
    done
    [[ -n "$output" ]] || return 1
    cat >"$output" <<'INSTALLER'
printf '%s\n' "$*" >"$installer_log"
mkdir -p "$HOME/.blood/bin"
cat >"$HOME/.blood/bin/blood" <<'BLOOD'
#!/bin/bash
printf '%s\n' "$*" >>"$blood_log"
[[ "$1" != --version ]] || echo "blood 1.2.3"
exit "$blood_status"
BLOOD
chmod +x "$HOME/.blood/bin/blood"
INSTALLER
  }
}

@test "blood runs on Ubuntu and Arch; macOS gets it from the Brewfile" {
  local platform
  for platform in ubuntu arch; do
    use_platform_for_test "$platform"
    component_runs_here blood
  done
  use_platform_for_test darwin
  assert_fails component_runs_here blood
  grep -qx 'brew "anomalyco/tap/blood"' "$DOTFILES_DIR/packages/bundle"
}

@test "blood install uses ~/.blood, even when BLOOD_HOME points elsewhere" {
  stub_blood_download
  BLOOD_HOME="$DOT_TEST_TMP/elsewhere" component_blood_install

  [ -x "$HOME/.blood/bin/blood" ]
  [ "$(cat "$installer_log")" = "--root $HOME/.blood" ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "blood install leaves an existing toolchain alone" {
  stub_blood_download
  component_blood_install
  rm "$installer_log"

  component_blood_install
  [ ! -e "$installer_log" ]
}

@test "blood install fails when the download fails and leaves no files" {
  curl() { return 22; }

  assert_fails component_blood_install
  [ ! -e "$HOME/.blood" ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "blood install fails when the installer fails and leaves no temporary files" {
  curl() {
    while [[ "$1" != -o ]]; do shift; done
    echo 'exit 1' >"$2"
  }

  assert_fails component_blood_install
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "blood update installs a missing toolchain and otherwise runs blood update" {
  stub_blood_download
  component_blood_update
  [ -e "$installer_log" ]
  [ ! -e "$blood_log" ]
  rm "$installer_log"

  component_blood_update
  [ "$(cat "$blood_log")" = update ]
  [ ! -e "$installer_log" ]
}

@test "blood update reports a failed update and keeps the toolchain" {
  stub_blood_download
  component_blood_install
  blood_status=2

  run component_blood_update
  [ "$status" -eq 1 ]
  output_has "Failed to update Blood"
  [ -x "$HOME/.blood/bin/blood" ]
}

@test "blood check warns about a missing toolchain and missing build tools" {
  run component_blood_check
  [ "$status" -eq 0 ]
  output_has "dot init --only blood"

  stub_blood_download
  component_blood_install
  command_exists() { [[ "$1" != ld.lld ]]; }
  run component_blood_check
  [ "$status" -eq 0 ]
  output_has "blood 1.2.3"
  output_has "Blood needs ld.lld"
  output_lacks "Blood needs clang"
}

@test "blood check fails when the installed binary does not run" {
  stub_blood_download
  component_blood_install
  blood_status=1

  run component_blood_check
  [ "$status" -eq 1 ]
  output_has "does not run"
}

@test "the Linux package lists have the compiler and linker that Blood needs" {
  local list name
  for list in apt pacman; do
    for name in clang lld; do
      grep -qx "$name" "$DOTFILES_DIR/packages/$list"
    done
  done
}

@test "Fish adds ~/.blood/bin to the end of PATH only when it exists" {
  local fish conf="$DOTFILES_DIR/stow/fish/.config/fish/conf.d/blood.fish"
  fish="$(command -v fish)" || skip "needs fish"
  # shellcheck disable=SC2016 # Fish expands these, not bash
  local show_path='source $argv[1]; string join : $PATH'

  [ "$(PATH=/usr/bin:/bin "$fish" --no-config -c "$show_path" "$conf")" = "/usr/bin:/bin" ]
  mkdir -p "$HOME/.blood/bin"
  [ "$(PATH=/usr/bin:/bin "$fish" --no-config -c "$show_path" "$conf")" = "/usr/bin:/bin:$HOME/.blood/bin" ]
}
