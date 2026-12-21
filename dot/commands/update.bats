#!/usr/bin/env bats
# Exercise update with a real fast-forward from a local fixture repository.

setup() {
  load "../tests/test-helpers"
  use_temporary_home

  upstream="$DOT_TEST_TMP/upstream"
  checkout="$DOT_TEST_TMP/checkout"
  lock="$XDG_STATE_HOME/dot/run.lock"
  export UPDATE_TEST_TRACE="$DOT_TEST_TMP/update-trace"
  unset_git_repository_environment
  export GIT_CONFIG_NOSYSTEM=1
  export GIT_CONFIG_GLOBAL=/dev/null
  # A commit or pull starts `git maintenance run --auto` in the background,
  # and the fixture has enough loose objects to repack. That repack deletes
  # loose objects while `git clone` copies them, and keeps running into teardown.
  export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=maintenance.auto GIT_CONFIG_VALUE_0=false
  git init -q -b main "$upstream"
  git -C "$upstream" config user.name 'Dot Test'
  git -C "$upstream" config user.email 'dot-test@example.invalid'
  cp -R "$DOT_TEST_ROOT" "$upstream/dot"
  git -C "$upstream" add dot
  git -C "$upstream" commit -qm 'Initial CLI fixture'
  git clone -q "$upstream" "$checkout"
  initial_head="$(git -C "$checkout" rev-parse HEAD)"

  cat >>"$upstream/dot/lib/components/stow.sh" <<'EOF'

component_stow_update() {
  local owner inode
  read -r owner <"$DOT_RUN_LOCK_DIR/pid" || return 1
  inode="$(stat -c %i "$DOT_RUN_LOCK_DIR" 2>/dev/null || stat -f %i "$DOT_RUN_LOCK_DIR")" || return 1
  printf 'update %s %s %s %s %s\n' "$owner" "$inode" "$$" "$DOT_VERBOSE" "$DOT_YES" >>"$UPDATE_TEST_TRACE"
}
EOF
  cat >>"$upstream/dot/lib/components/skills.sh" <<'EOF'

component_skills_update() {
  printf 'unexpected skills update\n' >>"$UPDATE_TEST_TRACE"
}
EOF
  git -C "$upstream" add dot
  git -C "$upstream" commit -qm 'Add update probes'
  upstream_head="$(git -C "$upstream" rev-parse HEAD)"

  cat >"$checkout/.git/hooks/post-merge" <<'EOF'
#!/bin/bash
lock="$XDG_STATE_HOME/dot/run.lock"
read -r owner <"$lock/pid" || exit 1
inode="$(stat -c %i "$lock" 2>/dev/null || stat -f %i "$lock")" || exit 1
printf 'pull %s %s\n' "$owner" "$inode" >>"$UPDATE_TEST_TRACE"
EOF
  chmod +x "$checkout/.git/hooks/post-merge"
}

teardown() {
  cleanup_dot_test
}

@test "dot update --dry-run does not pull or touch an active run lock" {
  mkdir -p "$lock"
  printf '%s\n' "$$" >"$lock/pid"
  local inode
  inode="$(stat -c %i "$lock" 2>/dev/null || stat -f %i "$lock")"

  run "$checkout/dot/bin/dot" update --dry-run --only stow,skills --skip skills
  [ "$status" -eq 0 ]
  [[ "$output" == *"Would run: git "*' pull --ff-only'* ]] || false
  [[ "$output" == *"Would run component_stow_install"* ]] || false
  [[ "$output" != *"Would run component_skills_install"* ]] || false
  [ "$(git -C "$checkout" rev-parse HEAD)" = "$initial_head" ]
  [ "$(git -C "$checkout" rev-parse origin/main)" = "$initial_head" ]
  [ "$(stat -c %i "$lock" 2>/dev/null || stat -f %i "$lock")" = "$inode" ]
  [ "$(<"$lock/pid")" = "$$" ]
  [ ! -e "$UPDATE_TEST_TRACE" ]
  [ -z "$(find "$HOME" -type l)" ]
}

@test "dot update re-execs after fast-forward with flags and the same lock" {
  run "$checkout/dot/bin/dot" --verbose --yes update --only stow,skills --skip skills
  [ "$status" -eq 0 ]
  [[ "$output" == *"restarting with the new version"* ]] || false
  [ "$(git -C "$checkout" rev-parse HEAD)" = "$upstream_head" ]
  [ ! -e "$lock" ]

  local step owner inode restarted
  read -r step owner inode <"$UPDATE_TEST_TRACE"
  [ "$step" = pull ]
  [[ "$owner" =~ ^[0-9]+$ && "$inode" =~ ^[0-9]+$ ]] || false
  printf -v restarted 'pull %s %s\nupdate %s %s %s true true' "$owner" "$inode" "$owner" "$inode" "$owner"
  [ "$(<"$UPDATE_TEST_TRACE")" = "$restarted" ]
}
