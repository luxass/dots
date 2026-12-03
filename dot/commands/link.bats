#!/usr/bin/env bats
# dot link and dot unlink: the ~/.local/bin/dot symlink, in a temporary HOME.
# The link points at this repository's dot/bin/dot, which the tests only read.
#
# On Bash 3.2 a failing [[ ]] fails a test only as its last command, so every
# [[ ]] here ends with `|| false`.

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  # The caller's PATH has ~/.local/bin unless a test says otherwise.
  DOT_CALLER_PATH="$HOME/.local/bin:/usr/bin:/bin"
}

teardown() {
  cleanup_dot_test
}

@test "dot link creates ~/.local/bin/dot pointing at the repository's dot/bin/dot" {
  run cmd_link
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Linked ~/.local/bin/dot -> $DOT_ROOT/bin/dot" ]
  [ "$DOT_LINK_PATH" = "$HOME/.local/bin/dot" ]
  [ -L "$DOT_LINK_PATH" ]
  [ "$(readlink "$DOT_LINK_PATH")" = "$DOT_ROOT/bin/dot" ]
  [ "$(realpath "$DOT_LINK_PATH")" = "$(realpath "$DOT_TEST_BIN")" ]
}

@test "the linked dot finds the repository and runs" {
  cmd_link

  run "$DOT_LINK_PATH" --version
  [ "$status" -eq 0 ]
  [ "$output" = "dot $DOT_VERSION" ]
}

@test "dot link replaces a symlink, even a dangling one, and a second run keeps it" {
  mkdir -p "$HOME/.local/bin"
  ln -s "$DOT_TEST_TMP/old-checkout/dot/bin/dot" "$DOT_LINK_PATH"

  run cmd_link
  [ "$status" -eq 0 ]
  [ "$(readlink "$DOT_LINK_PATH")" = "$DOT_ROOT/bin/dot" ]

  run cmd_link
  [ "$status" -eq 0 ]
  [ "$(readlink "$DOT_LINK_PATH")" = "$DOT_ROOT/bin/dot" ]
}

@test "dot link replaces a symlink to a directory without writing inside the directory" {
  mkdir -p "$HOME/.local/bin" "$DOT_TEST_TMP/old-checkout"
  ln -s "$DOT_TEST_TMP/old-checkout" "$DOT_LINK_PATH"

  run cmd_link
  [ "$status" -eq 0 ]
  [ "$(readlink "$DOT_LINK_PATH")" = "$DOT_ROOT/bin/dot" ]
  [ -z "$(find "$DOT_TEST_TMP/old-checkout" -mindepth 1)" ]
}

@test "dot link refuses to replace a regular file or a directory" {
  mkdir -p "$HOME/.local/bin"
  printf '#!/bin/sh\necho mine\n' >"$DOT_LINK_PATH"

  run cmd_link
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Refusing to replace ~/.local/bin/dot: it is not a symlink" ]
  [ ! -L "$DOT_LINK_PATH" ]
  [ "$(cat "$DOT_LINK_PATH")" = $'#!/bin/sh\necho mine' ]

  rm "$DOT_LINK_PATH"
  mkdir "$DOT_LINK_PATH"
  run cmd_link
  [ "$status" -eq 1 ]
  [ ! -L "$DOT_LINK_PATH" ]
  [ -d "$DOT_LINK_PATH" ]
  [ -z "$(find "$DOT_LINK_PATH" -mindepth 1)" ]
}

@test "dot link fails when ~/.local/bin cannot be created" {
  printf 'not a directory\n' >"$HOME/.local"

  run cmd_link
  [ "$status" -eq 1 ]
  [[ "$output" != *"Linked"* ]] || false
  [ "$(cat "$HOME/.local")" = 'not a directory' ]
}

@test "dot link warns when ~/.local/bin is not on the caller's PATH" {
  DOT_CALLER_PATH="/usr/bin:/bin"

  run cmd_link
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠ ~/.local/bin is not on PATH"* ]] || false
  [ -L "$DOT_LINK_PATH" ]

  # A trailing slash names the same directory.
  DOT_CALLER_PATH="/usr/bin:$HOME/.local/bin/"
  run cmd_link
  [ "$status" -eq 0 ]
  [[ "$output" != *"is not on PATH"* ]] || false
}

@test "dot link asks about the PATH dot started with, not the PATH dot_main sets" {
  DOT_CALLER_PATH="/usr/bin:/bin"

  # dot_main puts ~/.local/bin on its own PATH before the command runs.
  run dot_main link
  [ "$status" -eq 0 ]
  [[ "$output" == *"⚠ ~/.local/bin is not on PATH"* ]] || false
  [ "$(readlink "$DOT_LINK_PATH")" = "$DOT_ROOT/bin/dot" ]
}

@test "dot unlink removes the link that dot link created" {
  cmd_link

  run cmd_unlink
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Removed ~/.local/bin/dot" ]
  [ ! -L "$DOT_LINK_PATH" ]
  # Only the link is gone.
  [ -x "$DOT_ROOT/bin/dot" ]
}

@test "dot unlink only warns when there is no symlink" {
  run cmd_unlink
  [ "$status" -eq 0 ]
  [ "$output" = "⚠ No dot symlink at ~/.local/bin/dot" ]

  # A regular file is not dot's link, and it stays.
  mkdir -p "$HOME/.local/bin"
  printf 'mine\n' >"$DOT_LINK_PATH"
  run cmd_unlink
  [ "$status" -eq 0 ]
  [ "$output" = "⚠ No dot symlink at ~/.local/bin/dot" ]
  [ "$(cat "$DOT_LINK_PATH")" = mine ]
}

@test "dot unlink follows the link's path: a relative link into the repository goes, one that leaves through .. stays" {
  mkdir -p "$HOME/.local/bin"
  ln -sfn "$(relative_path_to_root "$HOME/.local/bin")${DOTFILES_DIR#/}/dot/bin/dot" "$DOT_LINK_PATH"
  run cmd_unlink
  [ "$status" -eq 0 ]
  [ ! -L "$DOT_LINK_PATH" ]

  # The text starts with the repository's path, but the path ends up outside it.
  ln -sfn "$DOTFILES_DIR/../elsewhere/dot" "$DOT_LINK_PATH"
  run cmd_unlink
  [ "$status" -eq 1 ]
  output_has "points outside this repository"
  [ -L "$DOT_LINK_PATH" ]
}

@test "dot unlink refuses a link that points outside the repository" {
  local target

  mkdir -p "$HOME/.local/bin"
  # Another checkout, then a path that only starts like this repository's.
  for target in "$DOT_TEST_TMP/other/dot/bin/dot" "$DOTFILES_DIR-other/dot/bin/dot"; do
    ln -sfn "$target" "$DOT_LINK_PATH"

    run cmd_unlink
    [ "$status" -eq 1 ]
    [ "$output" = "✗ ~/.local/bin/dot points outside this repository ($target); not removing it" ]
    [ "$(readlink "$DOT_LINK_PATH")" = "$target" ]
  done
}

@test "dot link and dot unlink reject extra arguments and change nothing" {
  run cmd_link extra
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Unexpected argument: extra" ]
  [ ! -L "$DOT_LINK_PATH" ]

  cmd_link
  run cmd_unlink extra
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Unexpected argument: extra" ]
  [ "$(readlink "$DOT_LINK_PATH")" = "$DOT_ROOT/bin/dot" ]
}
