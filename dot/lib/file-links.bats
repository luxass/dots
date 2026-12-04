#!/usr/bin/env bats
# File helpers: lexical paths, links into the repository, and atomic rewrites.
# shellcheck disable=SC2329 # write_file_atomically calls the writer functions by name

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
}

teardown() {
  cleanup_dot_test
}

@test "lexical_path removes dot segments and repeated slashes without reading the disk" {
  [ "$(lexical_path /a/b/../c)" = /a/c ]
  [ "$(lexical_path /a/./b//c/)" = /a/b/c ]
  [ "$(lexical_path /../a)" = /a ]
  [ "$(lexical_path /missing/dir/../file)" = /missing/file ]
  [ "$(lexical_path /)" = / ]
}

@test "link_points_into_repo resolves absolute and relative targets, even when missing" {
  mkdir -p "$HOME/links"
  ln -s "$DOTFILES_DIR/missing-file" "$HOME/links/absolute"
  ln -s "$(relative_path_to_root "$HOME/links")${DOTFILES_DIR#/}/missing-file" "$HOME/links/relative"
  ln -s /elsewhere/missing-file "$HOME/links/outside"

  link_points_into_repo "$HOME/links/absolute"
  link_points_into_repo "$HOME/links/relative"
  assert_fails link_points_into_repo "$HOME/links/outside"
}

@test "link_target_path prints the absolute target of absolute and relative links" {
  mkdir -p "$HOME/links"
  ln -s /elsewhere/./missing/../file "$HOME/links/absolute"
  ln -s ../sibling/file "$HOME/links/relative"

  [ "$(link_target_path "$HOME/links/absolute")" = /elsewhere/file ]
  [ "$(link_target_path "$HOME/links/relative")" = "$HOME/sibling/file" ]
  assert_fails link_target_path "$HOME/links/not-a-link"
}

@test "write_file_atomically replaces a file with the command's output and keeps its mode" {
  local target="$HOME/list"
  printf 'old\n' >"$target"
  chmod 0640 "$target"
  upper_case() { tr '[:lower:]' '[:upper:]' <"$1"; }

  write_file_atomically "$target" upper_case "$target"

  [ "$(cat "$target")" = OLD ]
  [ "$(find "$target" -perm 0640)" = "$target" ]
  [ "$(find "$HOME" -name 'list*' | wc -l | tr -d ' ')" = 1 ]
}

@test "write_file_atomically creates a missing file" {
  write_file_atomically "$HOME/new" printf 'created\n'
  [ "$(cat "$HOME/new")" = created ]
}

@test "write_file_atomically keeps the old file and removes its temporary file when the command fails" {
  local target="$HOME/list"
  printf 'old\n' >"$target"
  half_written() {
    printf 'partial\n'
    return 1
  }

  assert_fails write_file_atomically "$target" half_written

  [ "$(cat "$target")" = old ]
  [ "$(find "$HOME" -name 'list*' | wc -l | tr -d ' ')" = 1 ]
}

@test "write_file_atomically fails without writing when the directory is not writable" {
  [ "$(id -u)" -ne 0 ] || skip "root can write to a read-only directory"
  mkdir "$HOME/locked"
  printf 'old\n' >"$HOME/locked/list"
  chmod 0555 "$HOME/locked"

  run write_file_atomically "$HOME/locked/list" printf 'new\n'
  chmod 0755 "$HOME/locked"

  [ "$status" -eq 1 ]
  [ "$(cat "$HOME/locked/list")" = old ]
}
