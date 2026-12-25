#!/usr/bin/env bats
# shellcheck disable=SC2329 # the component calls the test stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  MISE_LOG="$DOT_TEST_TMP/mise.log"
  : >"$MISE_LOG"
  MISE_FAILS=""
  command_exists() { return 0; }
  mise() {
    printf '%s\n' "$*" >>"$MISE_LOG"
    [[ -z "$MISE_FAILS" || "$*" != *"$MISE_FAILS"* ]]
  }
}

teardown() { cleanup_dot_test; }

@test "mise_tools installs from HOME, so a project's mise.toml adds nothing" {
  run component_mise_tools_install
  [ "$status" -eq 0 ]
  [ "$(<"$MISE_LOG")" = "-C $HOME install --yes" ]
}

@test "mise_tools update installs new list entries before it upgrades" {
  run component_mise_tools_update
  [ "$status" -eq 0 ]
  [ "$(<"$MISE_LOG")" = "-C $HOME install --yes"$'\n'"-C $HOME upgrade --yes" ]
}

@test "mise_tools update reports a failed install and does not upgrade" {
  MISE_FAILS=install
  run component_mise_tools_update
  [ "$status" -eq 1 ]
  output_has "could not install every shared tool"
  [ "$(<"$MISE_LOG")" = "-C $HOME install --yes" ]
}

@test "mise_tools check names the missing tool" {
  MISE_FAILS="which codex"
  run component_mise_tools_check
  [ "$status" -eq 1 ]
  output_has "✓ claude" "codex is missing"
}

@test "mise_tools warns about a copy in ~/.local/bin and leaves it there" {
  mkdir -p "$HOME/.local/bin"
  printf 'old copy\n' >"$HOME/.local/bin/claude"
  run component_mise_tools_install
  [ "$status" -eq 0 ]
  output_has "can hide mise's claude"
  [ "$(<"$HOME/.local/bin/claude")" = "old copy" ]
}

@test "the tracked mise list has one tool for each command that doctor checks" {
  local tools
  tools="$(grep -c ' = "latest"$' "$STOW_DIR/mise/.config/mise/config.toml")"
  [ "$tools" -eq "${#MISE_TOOL_COMMANDS[@]}" ]
}
