#!/usr/bin/env bats
# Fish worktree helpers: wt, wtcd, wtd, wtl, wtp, wtr, and the __wt.* functions
# they share. Every test builds throwaway Git repositories under a temporary HOME
# and loads only the tracked functions, so no real repository, Git configuration,
# or Fish configuration is used.

bats_require_minimum_version 1.5.0 # run --separate-stderr

setup() {
  load "../../tests/test-helpers"
  use_temporary_home
  FISH="$(command -v fish)" || skip "needs fish"
  WT_FUNCTIONS="$DOT_TEST_ROOT/../stow/fish/.config/fish/functions"
  # Git reports physical paths, and macOS keeps temporary directories behind a symlink.
  WT_ROOT="$(cd "$DOT_TEST_TMP" && pwd -P)"
  REPO="$WT_ROOT/repo"
  NO_REPO="$WT_ROOT/no-repo"
  mkdir "$NO_REPO"

  unset_git_repository_environment
  # No Git configuration loads, so nothing asks for the user's signing key. The
  # fixture commits take their identity from the environment instead.
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  export GIT_AUTHOR_NAME="Dot Test" GIT_AUTHOR_EMAIL="dot-test@example.invalid"
  export GIT_COMMITTER_NAME="Dot Test" GIT_COMMITTER_EMAIL="dot-test@example.invalid"
  # Git never looks for a repository above the temporary directory.
  export GIT_CEILING_DIRECTORIES="$WT_ROOT"
  unset WT_DIR
}

teardown() {
  cleanup_dot_test
}

# wt_fish DIRECTORY FUNCTION [ARGUMENT...]: call FUNCTION in DIRECTORY, in a Fish
# that loads the tracked functions and no configuration.
wt_fish() {
  local directory="$1"
  shift
  # shellcheck disable=SC2016 # Fish expands $argv, not bash
  (cd "$directory" && "$FISH" --no-config \
    -c 'set -p fish_function_path $argv[1]; $argv[2..-1]' "$WT_FUNCTIONS" "$@")
}

# wtcd_then_pwd DIRECTORY [ARGUMENT...]: call wtcd in DIRECTORY, then print the
# physical directory that Fish ended in.
wtcd_then_pwd() {
  local directory="$1"
  shift
  # shellcheck disable=SC2016 # Fish expands $argv, not bash
  (cd "$directory" && "$FISH" --no-config \
    -c 'set -p fish_function_path $argv[1]; wtcd $argv[2..-1]; and pwd -P' "$WT_FUNCTIONS" "$@")
}

# commit_in CHECKOUT MESSAGE: add an empty commit to the branch checked out there.
commit_in() {
  git -C "$1" commit --quiet --allow-empty -m "$2"
}

# create_repository DIRECTORY [BRANCH]: a repository with one commit on BRANCH
# (main unless given).
create_repository() {
  git init --quiet -b "${2:-main}" "$1" || return 1
  commit_in "$1" "Initial commit"
}

# create_bare_root DIRECTORY: the bare-root layout. DIRECTORY/.bare is a bare
# repository with one commit on main, DIRECTORY/.git points at it, and worktrees
# belong beside them.
create_bare_root() {
  create_repository "$WT_ROOT/bare-root-source" || return 1
  mkdir -p "$1" || return 1
  git clone --quiet --bare "$WT_ROOT/bare-root-source" "$1/.bare" || return 1
  printf 'gitdir: ./.bare\n' >"$1/.git"
}

# create_repository_with_origin: REPO is a clone of a second local repository,
# ORIGIN. After the clone, ORIGIN gains the branch review/topic with one commit,
# so REPO knows nothing about that branch until it fetches.
create_repository_with_origin() {
  ORIGIN="$WT_ROOT/origin"
  create_repository "$ORIGIN" || return 1
  git clone --quiet "$ORIGIN" "$REPO" || return 1
  git -C "$ORIGIN" checkout --quiet -b review/topic || return 1
  commit_in "$ORIGIN" "Topic commit"
}

# add_worktree REPOSITORY DIRECTORY BRANCH: link a worktree with the new BRANCH
# at REPOSITORY.worktrees/DIRECTORY, without going through wt.
add_worktree() {
  git -C "$1" worktree add --quiet -b "$3" "$1.worktrees/$2"
}

# branch_exists REPOSITORY BRANCH: succeed when the local branch exists.
branch_exists() {
  git -C "$1" show-ref --verify --quiet "refs/heads/$2"
}

# head_branch CHECKOUT: print the branch checked out there. Fails when HEAD is detached.
head_branch() {
  git -C "$1" symbolic-ref --quiet --short HEAD
}

# commit_at CHECKOUT REVISION: print the commit that REVISION names.
commit_at() {
  git -C "$1" rev-parse --verify --quiet "$2^{commit}"
}

# same_commit CHECKOUT REVISION OTHER_CHECKOUT OTHER_REVISION: succeed when both
# revisions exist and name the same commit.
same_commit() {
  local first second
  first="$(commit_at "$1" "$2")" || return 1
  second="$(commit_at "$3" "$4")" || return 1
  [ "$first" = "$second" ]
}

# worktree_count REPOSITORY: print how many checkouts Git has registered there,
# the primary checkout included.
worktree_count() {
  git -C "$1" worktree list --porcelain | grep -c '^worktree '
}

# assert_contains TEXT PART: fail unless TEXT contains PART. The tests use this
# instead of [[ ]]: on Bash 3.2 a failing [[ ]] does not stop a test unless it is
# the last command.
assert_contains() {
  if [[ "$1" != *"$2"* ]]; then
    printf 'expected to find: %s\nin: %s\n' "$2" "$1"
    return 1
  fi
}

# assert_help_succeeds USAGE FUNCTION: --help and -h print USAGE on stdout,
# print nothing on stderr, and succeed. No repository is needed.
assert_help_succeeds() {
  local flag
  for flag in --help -h; do
    run --separate-stderr wt_fish "$NO_REPO" "$2" "$flag"
    if [ "$status" -ne 0 ] || [ "$output" != "$1" ] || [ -n "$stderr" ]; then
      printf '%s %s: status %s\nstdout: %s\nstderr: %s\n' "$2" "$flag" "$status" "$output" "$stderr"
      return 1
    fi
  done
}

# assert_usage_error USAGE FUNCTION [ARGUMENT...]: the call fails, prints USAGE
# on stderr, and prints nothing on stdout. No repository is needed.
assert_usage_error() {
  local usage="$1"
  shift
  run --separate-stderr wt_fish "$NO_REPO" "$@"
  if [ "$status" -eq 0 ] || [ "$stderr" != "$usage" ] || [ -n "$output" ]; then
    printf '%s: status %s\nstdout: %s\nstderr: %s\n' "$*" "$status" "$output" "$stderr"
    return 1
  fi
}

# __wt.slug

@test "__wt.slug turns slashes and spaces into dashes" {
  run wt_fish "$NO_REPO" __wt.slug "feature/Login Page"
  [ "$status" -eq 0 ]
  [ "$output" = "feature-Login-Page" ]
}

@test "__wt.slug replaces unsafe characters and keeps letters, digits, dots, underscores, and dashes" {
  run wt_fish "$NO_REPO" __wt.slug "fix#12@v1.2_rc-3"
  [ "$status" -eq 0 ]
  [ "$output" = "fix-12-v1.2_rc-3" ]
}

@test "__wt.slug collapses repeated dashes" {
  run wt_fish "$NO_REPO" __wt.slug "a//b--c  d#+e"
  [ "$status" -eq 0 ]
  [ "$output" = "a-b-c-d-e" ]
}

@test "__wt.slug trims leading and trailing dashes" {
  run wt_fish "$NO_REPO" __wt.slug "/-release/1.0-/"
  [ "$status" -eq 0 ]
  [ "$output" = "release-1.0" ]
}

@test "__wt.slug fails with a message for an empty or all-unsafe name" {
  local name
  for name in "" "///" "+@+" "- -"; do
    run --separate-stderr wt_fish "$NO_REPO" __wt.slug "$name"
    [ "$status" -ne 0 ]
    [ -z "$output" ]
    assert_contains "$stderr" "cannot make a directory name from '$name'"
  done
}

# __wt.dir

@test "__wt.dir prints <repo>.worktrees beside a normal checkout" {
  create_repository "$REPO"
  mkdir "$REPO/src"

  run wt_fish "$REPO" __wt.dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO.worktrees" ]

  run wt_fish "$REPO/src" __wt.dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO.worktrees" ]
}

@test "__wt.dir prints the same directory from inside a linked worktree" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature

  run wt_fish "$REPO.worktrees/feature" __wt.dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO.worktrees" ]
}

@test "__wt.dir prints WT_DIR when it is set, inside or outside a repository" {
  create_repository "$REPO"

  WT_DIR="$WT_ROOT/custom worktrees/" run wt_fish "$REPO" __wt.dir
  [ "$status" -eq 0 ]
  [ "$output" = "$WT_ROOT/custom worktrees" ]

  WT_DIR="$WT_ROOT/custom worktrees/" run wt_fish "$NO_REPO" __wt.dir
  [ "$status" -eq 0 ]
  [ "$output" = "$WT_ROOT/custom worktrees" ]
}

@test "__wt.dir ignores an empty WT_DIR" {
  create_repository "$REPO"

  WT_DIR="" run wt_fish "$REPO" __wt.dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO.worktrees" ]
}

@test "__wt.dir fails with a message outside a repository when WT_DIR is not set" {
  run --separate-stderr wt_fish "$NO_REPO" __wt.dir
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  assert_contains "$stderr" "not inside a Git repository and WT_DIR is not set"
}

@test "__wt.dir prints the directory that holds .bare in a bare-root layout" {
  local root="$WT_ROOT/project"
  create_bare_root "$root"
  git -C "$root" worktree add --quiet -b feature "$root/feature"

  local directory
  for directory in "$root" "$root/.bare" "$root/feature"; do
    run wt_fish "$directory" __wt.dir
    [ "$status" -eq 0 ]
    [ "$output" = "$root" ]
  done
}

@test "__wt.dir succeeds when the Git directory is not named .git or .bare" {
  git init --quiet -b main --separate-git-dir "$WT_ROOT/repo-git-dir" "$REPO"

  run wt_fish "$REPO" __wt.dir
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO.worktrees" ]
}

@test "__wt.dir fails with a message in a bare repository that is not named .bare" {
  git init --quiet --bare -b main "$WT_ROOT/project.git"

  run --separate-stderr wt_fish "$WT_ROOT/project.git" __wt.dir
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  assert_contains "$stderr" "cannot infer a worktree directory"
  assert_contains "$stderr" "WT_DIR"
}

# __wt.default_branch

@test "__wt.default_branch prefers main, then master, then the current branch" {
  create_repository "$REPO" trunk

  run wt_fish "$REPO" __wt.default_branch
  [ "$status" -eq 0 ]
  [ "$output" = trunk ]

  git -C "$REPO" branch master
  run wt_fish "$REPO" __wt.default_branch
  [ "$status" -eq 0 ]
  [ "$output" = master ]

  git -C "$REPO" branch main
  run wt_fish "$REPO" __wt.default_branch
  [ "$status" -eq 0 ]
  [ "$output" = main ]
}

@test "__wt.default_branch follows origin/HEAD and prefers its local branch" {
  create_repository "$WT_ROOT/origin" develop
  git clone --quiet "$WT_ROOT/origin" "$REPO"
  # A local main must not win over the branch that origin calls its default.
  git -C "$REPO" branch main

  run wt_fish "$REPO" __wt.default_branch
  [ "$status" -eq 0 ]
  [ "$output" = develop ]

  git -C "$REPO" checkout --quiet main
  git -C "$REPO" branch --quiet -D develop
  run wt_fish "$REPO" __wt.default_branch
  [ "$status" -eq 0 ]
  [ "$output" = origin/develop ]
}

@test "__wt.default_branch fails with a message outside a repository" {
  run --separate-stderr wt_fish "$NO_REPO" __wt.default_branch
  [ "$status" -ne 0 ]
  [ -z "$output" ]
  assert_contains "$stderr" "not inside a Git repository"
}

# wt

@test "wt creates a slugged worktree directory and a new branch from the default branch" {
  create_repository "$REPO"
  # The primary checkout moves to another branch, so the default branch is not HEAD.
  git -C "$REPO" checkout --quiet -b other
  commit_in "$REPO" "Commit on other"

  run wt_fish "$REPO" wt feature/login
  [ "$status" -eq 0 ]
  [ "$(head_branch "$REPO.worktrees/feature-login")" = feature/login ]
  same_commit "$REPO" feature/login "$REPO" main
  assert_fails same_commit "$REPO" feature/login "$REPO" other
}

@test "wt checks out an existing local branch instead of creating one" {
  create_repository "$REPO"
  git -C "$REPO" branch existing
  commit_in "$REPO" "Later commit on main"
  local existing_commit
  existing_commit="$(commit_at "$REPO" existing)"

  run wt_fish "$REPO" wt existing
  [ "$status" -eq 0 ]
  [ "$(head_branch "$REPO.worktrees/existing")" = existing ]
  [ "$(commit_at "$REPO" existing)" = "$existing_commit" ]
  assert_fails same_commit "$REPO" existing "$REPO" main
}

@test "wt starts the new branch from an explicit base" {
  create_repository "$REPO"
  git -C "$REPO" branch release
  commit_in "$REPO" "Later commit on main"

  run wt_fish "$REPO" wt hotfix release
  [ "$status" -eq 0 ]
  [ "$(head_branch "$REPO.worktrees/hotfix")" = hotfix ]
  same_commit "$REPO" hotfix "$REPO" release
  assert_fails same_commit "$REPO" hotfix "$REPO" main
}

@test "wt creates the worktree under WT_DIR when it is set" {
  create_repository "$REPO"
  local worktree_dir="$WT_ROOT/custom worktrees"

  WT_DIR="$worktree_dir" run wt_fish "$REPO" wt feature
  [ "$status" -eq 0 ]
  [ "$(head_branch "$worktree_dir/feature")" = feature ]
  [ ! -e "$REPO.worktrees" ]
}

@test "wt creates the worktree beside .bare in a bare-root layout" {
  local root="$WT_ROOT/project"
  create_bare_root "$root"

  run wt_fish "$root" wt feature/login
  [ "$status" -eq 0 ]
  [ "$(head_branch "$root/feature-login")" = feature/login ]
  same_commit "$root/.bare" feature/login "$root/.bare" main
}

@test "wt works when the repository path contains a space" {
  local repo="$WT_ROOT/my projects/repo one"
  create_repository "$repo"

  run wt_fish "$repo" wt feature/space
  [ "$status" -eq 0 ]
  [ "$(head_branch "$repo.worktrees/feature-space")" = feature/space ]
  same_commit "$repo" feature/space "$repo" main
}

@test "wt fails and changes nothing when the directory already exists" {
  create_repository "$REPO"
  mkdir -p "$REPO.worktrees/feature"
  echo keep >"$REPO.worktrees/feature/notes"

  run --separate-stderr wt_fish "$REPO" wt feature
  [ "$status" -ne 0 ]
  assert_contains "$stderr" "$REPO.worktrees/feature already exists"
  assert_fails branch_exists "$REPO" feature
  [ "$(worktree_count "$REPO")" -eq 1 ]
  [ "$(cat "$REPO.worktrees/feature/notes")" = keep ]
}

@test "wt refuses a branch whose slug matches an existing worktree directory" {
  create_repository "$REPO"
  add_worktree "$REPO" feature-login feature/login

  run --separate-stderr wt_fish "$REPO" wt feature-login
  [ "$status" -ne 0 ]
  assert_contains "$stderr" "$REPO.worktrees/feature-login already exists"
  assert_fails branch_exists "$REPO" feature-login
  [ "$(head_branch "$REPO.worktrees/feature-login")" = feature/login ]
}

@test "wt fails with a message outside a repository, with or without WT_DIR" {
  run --separate-stderr wt_fish "$NO_REPO" wt feature
  [ "$status" -ne 0 ]
  assert_contains "$stderr" "not inside a Git repository"

  WT_DIR="$WT_ROOT/custom" run --separate-stderr wt_fish "$NO_REPO" wt feature
  [ "$status" -ne 0 ]
  assert_contains "$stderr" "not inside a Git repository"
  [ ! -e "$WT_ROOT/custom" ]
}

@test "wt fails with a message when the branch name has no safe characters" {
  create_repository "$REPO"

  run --separate-stderr wt_fish "$REPO" wt "+++"
  [ "$status" -ne 0 ]
  assert_contains "$stderr" "cannot make a directory name from '+++'"
  assert_fails branch_exists "$REPO" "+++"
  [ ! -e "$REPO.worktrees" ]
}

@test "wt fails and creates no branch when the repository has no default branch" {
  create_repository "$REPO" trunk
  git -C "$REPO" checkout --quiet --detach

  run wt_fish "$REPO" wt feature
  [ "$status" -ne 0 ]
  assert_fails branch_exists "$REPO" feature
  [ "$(worktree_count "$REPO")" -eq 1 ]
  [ ! -e "$REPO.worktrees/feature" ]
}

# wtr

@test "wtr removes the worktree and deletes its branch" {
  create_repository "$REPO"
  add_worktree "$REPO" feature-login feature/login

  run wt_fish "$REPO" wtr feature-login
  [ "$status" -eq 0 ]
  [ ! -e "$REPO.worktrees/feature-login" ]
  [ "$(worktree_count "$REPO")" -eq 1 ]
  assert_fails branch_exists "$REPO" feature/login
}

@test "wtr --keep removes the worktree and leaves its branch" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature
  add_worktree "$REPO" other other

  run wt_fish "$REPO" wtr --keep feature
  [ "$status" -eq 0 ]
  [ ! -e "$REPO.worktrees/feature" ]
  branch_exists "$REPO" feature

  run wt_fish "$REPO" wtr -k other
  [ "$status" -eq 0 ]
  [ ! -e "$REPO.worktrees/other" ]
  branch_exists "$REPO" other
}

@test "wtr accepts an absolute worktree path" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature

  run wt_fish "$REPO" wtr "$REPO.worktrees/feature"
  [ "$status" -eq 0 ]
  [ ! -e "$REPO.worktrees/feature" ]
  assert_fails branch_exists "$REPO" feature
}

@test "wtr removes a worktree when the repository and directory names contain spaces" {
  local repo="$WT_ROOT/my projects/repo one"
  create_repository "$repo"
  add_worktree "$repo" "feature one" feature-one

  run wt_fish "$repo" wtr "feature one"
  [ "$status" -eq 0 ]
  [ ! -e "$repo.worktrees/feature one" ]
  assert_fails branch_exists "$repo" feature-one
}

@test "wtr removes a detached worktree and deletes no branch" {
  create_repository "$REPO"
  git -C "$REPO" worktree add --quiet --detach "$REPO.worktrees/review"

  run wt_fish "$REPO" wtr review
  [ "$status" -eq 0 ]
  [ ! -e "$REPO.worktrees/review" ]
  branch_exists "$REPO" main
}

@test "wtr deletes the branch when run from inside the worktree it removes" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature

  run wt_fish "$REPO.worktrees/feature" wtr feature
  [ "$status" -eq 0 ]
  [ ! -e "$REPO.worktrees/feature" ]
  assert_fails branch_exists "$REPO" feature
}

@test "wtr refuses a worktree with uncommitted changes and leaves the directory and branch" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature
  echo draft >"$REPO.worktrees/feature/notes"
  git -C "$REPO.worktrees/feature" add notes

  run wt_fish "$REPO" wtr feature
  [ "$status" -ne 0 ]
  [ "$(cat "$REPO.worktrees/feature/notes")" = draft ]
  [ "$(head_branch "$REPO.worktrees/feature")" = feature ]
  [ "$(worktree_count "$REPO")" -eq 2 ]
}

@test "wtr removes the worktree, keeps a branch with unmerged commits, and fails" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature
  commit_in "$REPO.worktrees/feature" "Unmerged work"

  run wt_fish "$REPO" wtr feature
  [ "$status" -ne 0 ]
  [ ! -e "$REPO.worktrees/feature" ]
  branch_exists "$REPO" feature
}

@test "wtr fails for a directory that does not exist" {
  create_repository "$REPO"
  # wtr takes a directory, so a branch with the same name is not its business.
  git -C "$REPO" branch missing

  run --separate-stderr wt_fish "$REPO" wtr missing
  [ "$status" -ne 0 ]
  assert_contains "$stderr" "$REPO.worktrees/missing does not exist"
  branch_exists "$REPO" missing
}

@test "wtr fails for a directory that is not a worktree and deletes no branch" {
  # Git run in a plain directory beside .bare reads the repository's own HEAD,
  # so wtr sees the branch main there. It must not delete it.
  local root="$WT_ROOT/project"
  create_bare_root "$root"
  mkdir "$root/notes"
  [ "$(head_branch "$root/notes")" = main ]

  run wt_fish "$root" wtr notes
  [ "$status" -ne 0 ]
  [ -d "$root/notes" ]
  branch_exists "$root/.bare" main
}

# wtd

@test "wtd creates a detached worktree at the fetched commit of an origin branch" {
  create_repository_with_origin
  assert_fails commit_at "$REPO" origin/review/topic

  run wt_fish "$REPO" wtd review/topic
  [ "$status" -eq 0 ]
  same_commit "$REPO.worktrees/review-topic" HEAD "$ORIGIN" review/topic
  assert_fails head_branch "$REPO.worktrees/review-topic"
  assert_fails branch_exists "$REPO" review/topic
}

@test "wtd uses the given directory name instead of the slug" {
  create_repository_with_origin

  run wt_fish "$REPO" wtd review/topic "topic review"
  [ "$status" -eq 0 ]
  same_commit "$REPO.worktrees/topic review" HEAD "$ORIGIN" review/topic
  [ ! -e "$REPO.worktrees/review-topic" ]
}

@test "wtd fails and adds no worktree when the directory already exists" {
  create_repository_with_origin
  mkdir -p "$REPO.worktrees/review-topic"

  run --separate-stderr wt_fish "$REPO" wtd review/topic
  [ "$status" -ne 0 ]
  assert_contains "$stderr" "$REPO.worktrees/review-topic already exists"
  [ "$(worktree_count "$REPO")" -eq 1 ]
}

@test "wtd fails and adds no worktree for a branch that origin does not have" {
  create_repository_with_origin

  run wt_fish "$REPO" wtd missing/branch
  [ "$status" -ne 0 ]
  [ ! -e "$REPO.worktrees/missing-branch" ]
  [ "$(worktree_count "$REPO")" -eq 1 ]
}

# wtcd, wtl, wtp

@test "wtcd changes into a worktree by its directory name" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature

  run wtcd_then_pwd "$REPO" feature
  [ "$status" -eq 0 ]
  [ "$output" = "$REPO.worktrees/feature" ]
}

@test "wtcd changes into a worktree when the repository and directory names contain spaces" {
  local repo="$WT_ROOT/my projects/repo one"
  create_repository "$repo"
  add_worktree "$repo" "feature one" feature-one

  run wtcd_then_pwd "$repo" "feature one"
  [ "$status" -eq 0 ]
  [ "$output" = "$repo.worktrees/feature one" ]
}

@test "wtcd changes into an absolute path as given" {
  create_repository "$REPO"

  run wtcd_then_pwd "$REPO" "$NO_REPO"
  [ "$status" -eq 0 ]
  [ "$output" = "$NO_REPO" ]
}

@test "wtcd fails for a worktree directory that does not exist" {
  create_repository "$REPO"

  run wtcd_then_pwd "$REPO" missing
  [ "$status" -ne 0 ]
}

@test "wtl lists the primary checkout and its linked worktrees" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature

  run wt_fish "$REPO" wtl
  [ "$status" -eq 0 ]
  [ "${#lines[@]}" -eq 2 ]
  assert_contains "${lines[0]}" "$REPO "
  assert_contains "${lines[0]}" "[main]"
  assert_contains "${lines[1]}" "$REPO.worktrees/feature "
  assert_contains "${lines[1]}" "[feature]"
}

@test "wtp prunes the metadata of a worktree whose directory was deleted" {
  create_repository "$REPO"
  add_worktree "$REPO" feature feature
  rm -rf "$REPO.worktrees/feature"
  [ "$(worktree_count "$REPO")" -eq 2 ]

  run wt_fish "$REPO" wtp
  [ "$status" -eq 0 ]
  [ "$(worktree_count "$REPO")" -eq 1 ]
  branch_exists "$REPO" feature
}

# Usage: --help succeeds on stdout, a wrong argument count fails on stderr.

@test "wt --help prints usage and succeeds" {
  assert_help_succeeds "Usage: wt branch [base]" wt
}

@test "wtd --help prints usage and succeeds" {
  assert_help_succeeds "Usage: wtd branch [directory]" wtd
}

@test "wtr --help prints usage and succeeds" {
  assert_help_succeeds "Usage: wtr [-k|--keep] directory" wtr
}

@test "wtcd --help prints usage and succeeds" {
  assert_help_succeeds "Usage: wtcd directory" wtcd
}

@test "wt prints usage on stderr and fails for a wrong argument count" {
  assert_usage_error "Usage: wt branch [base]" wt
  assert_usage_error "Usage: wt branch [base]" wt one two three
}

@test "wtd prints usage on stderr and fails for a wrong argument count" {
  assert_usage_error "Usage: wtd branch [directory]" wtd
  assert_usage_error "Usage: wtd branch [directory]" wtd one two three
}

@test "wtr prints usage on stderr and fails for a wrong argument count" {
  assert_usage_error "Usage: wtr [-k|--keep] directory" wtr
  assert_usage_error "Usage: wtr [-k|--keep] directory" wtr --keep
  assert_usage_error "Usage: wtr [-k|--keep] directory" wtr one two
}

@test "wtcd prints usage on stderr and fails for a wrong argument count" {
  assert_usage_error "Usage: wtcd directory" wtcd
  assert_usage_error "Usage: wtcd directory" wtcd one two
}
