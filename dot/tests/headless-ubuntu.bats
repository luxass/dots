#!/usr/bin/env bats
# headless-ubuntu: what goes into the snapshot the container receives. The
# container run itself needs Docker and is not part of these tests.

setup() {
  load "test-helpers"
  use_temporary_home
  unset_git_repository_environment
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  export GIT_AUTHOR_NAME='Dot Test' GIT_AUTHOR_EMAIL='dot-test@example.invalid'
  export GIT_COMMITTER_NAME='Dot Test' GIT_COMMITTER_EMAIL='dot-test@example.invalid'
  # shellcheck source=headless-ubuntu
  source "$DOT_TEST_ROOT/tests/headless-ubuntu"

  repo="$DOT_TEST_TMP/repo with space"
  git init -q -b main "$repo"
  mkdir -p "$repo/dir"
  printf 'tracked\n' >"$repo/dir/tracked.txt"
  printf 'deleted\n' >"$repo/deleted.txt"
  printf '.env\nnode_modules\n' >"$repo/.gitignore"
  git -C "$repo" add .
  git -C "$repo" commit -qm 'Fixture'
}

teardown() {
  cleanup_dot_test
}

# archived_paths: the paths in the snapshot archive, sorted, without trailing slashes.
archived_paths() {
  snapshot_archive "$repo" | tar -tf - | sed 's|/$||' | sort
}

@test "the snapshot holds tracked and untracked files, with uncommitted edits" {
  printf 'edited\n' >"$repo/dir/tracked.txt"
  printf 'new\n' >"$repo/untracked file.txt"

  [ "$(archived_paths)" = ".gitignore
deleted.txt
dir/tracked.txt
untracked file.txt" ]
  [ "$(snapshot_archive "$repo" | tar -xOf - dir/tracked.txt)" = edited ]
}

@test "the snapshot leaves out ignored files, .git, and tracked files deleted from the working tree" {
  printf 'local value\n' >"$repo/.env"
  mkdir -p "$repo/node_modules/package"
  printf '{}\n' >"$repo/node_modules/package/package.json"
  rm "$repo/deleted.txt"

  [ "$(archived_paths)" = ".gitignore
dir/tracked.txt" ]
}

@test "the snapshot does not follow an untracked nested repository" {
  git init -q -b main "$repo/nested"
  printf 'inner\n' >"$repo/nested/inner.txt"
  git -C "$repo/nested" add .
  git -C "$repo/nested" commit -qm 'Nested'

  run archived_paths
  [ "$status" -eq 0 ]
  [[ "$output" != *"nested/inner.txt"* ]] || false
  [[ "$output" != *".git/"* ]] || false
}

@test "the snapshot keeps symlinks as links and the executable bit" {
  ln -s dir/tracked.txt "$repo/link"
  printf '#!/bin/sh\n' >"$repo/tool"
  chmod 0755 "$repo/tool"
  mkdir "$DOT_TEST_TMP/unpacked"

  snapshot_archive "$repo" | tar -xf - -C "$DOT_TEST_TMP/unpacked"

  [ "$(readlink "$DOT_TEST_TMP/unpacked/link")" = dir/tracked.txt ]
  [ -x "$DOT_TEST_TMP/unpacked/tool" ]
}

@test "the container learns the script's name for the shared checks' messages" {
  docker() {
    if [[ "$1" == run ]]; then
      printf '%s\n' "${@: -1}" >"$DOT_TEST_TMP/script"
      cat >/dev/null
    fi
  }
  snapshot_archive() { :; }

  run main
  [ "$status" -eq 0 ]
  [[ "$(<"$DOT_TEST_TMP/script")" == "HEADLESS_TEST_NAME=headless-ubuntu; "* ]] || false
  grep -q 'check_shell_tools' "$DOT_TEST_TMP/script"
}
