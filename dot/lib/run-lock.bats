#!/usr/bin/env bats
# Run lock: one dot init or update at a time. acquire_run_lock sets an EXIT
# trap, so tests that take the lock do it in a subshell.

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  LIVE_HOLDER_PID=""
}

teardown() {
  if [[ -n "$LIVE_HOLDER_PID" ]]; then
    kill "$LIVE_HOLDER_PID" 2>/dev/null || true
    wait "$LIVE_HOLDER_PID" 2>/dev/null || true
  fi
  cleanup_dot_test
}

# start_live_holder: a process that stays alive for the test, in LIVE_HOLDER_PID.
start_live_holder() {
  sleep 30 &
  LIVE_HOLDER_PID=$!
}

# write_lock PID: a run lock held by PID.
write_lock() {
  mkdir -p "$DOT_RUN_LOCK_DIR"
  echo "$1" >"$DOT_RUN_LOCK_DIR/pid"
}

# dead_pid: print the PID of a process that has already exited.
dead_pid() {
  sleep 0 &
  wait "$!"
  echo "$!"
}

@test "acquire creates the lock with this PID, and exit releases it" {
  (
    acquire_run_lock
    [ "$(cat "$DOT_RUN_LOCK_DIR/pid")" = "$$" ]
  )
  [ ! -e "$DOT_RUN_LOCK_DIR" ]
}

@test "a lock held by a live process blocks another run" {
  start_live_holder
  write_lock "$LIVE_HOLDER_PID"

  run acquire_run_lock
  [ "$status" -eq 1 ]
  [[ "$output" == *"Another dot run holds the run lock (pid $LIVE_HOLDER_PID)"* ]] || false
  [ "$(cat "$DOT_RUN_LOCK_DIR/pid")" = "$LIVE_HOLDER_PID" ]
}

@test "a lock without a PID blocks another run" {
  # Another run has made the directory and is about to write its PID.
  mkdir -p "$DOT_RUN_LOCK_DIR"

  run acquire_run_lock
  [ "$status" -eq 1 ]
  [[ "$output" == *"(pid unknown)"* ]] || false
  [ -d "$DOT_RUN_LOCK_DIR" ]
}

@test "a lock left by a dead process is taken over" {
  write_lock "$(dead_pid)"

  (
    acquire_run_lock
    [ "$(cat "$DOT_RUN_LOCK_DIR/pid")" = "$$" ]
    [ ! -e "$DOT_RUN_LOCK_DIR.takeover" ]
  )
  [ ! -e "$DOT_RUN_LOCK_DIR" ]
}

@test "only one run takes over a stale lock while another takeover is in progress" {
  local stale
  stale="$(dead_pid)"
  write_lock "$stale"
  mkdir "$DOT_RUN_LOCK_DIR.takeover"

  run acquire_run_lock
  [ "$status" -eq 1 ]
  [[ "$output" == *"Another dot run is taking over a stale run lock"* ]] || false
  [ "$(cat "$DOT_RUN_LOCK_DIR/pid")" = "$stale" ]
  [ -d "$DOT_RUN_LOCK_DIR.takeover" ]
}

@test "a run that saw a stale lock does not remove the lock another run took meanwhile" {
  local stale
  stale="$(dead_pid)"
  # This run read the dead PID, then a faster run replaced the lock.
  start_live_holder
  write_lock "$LIVE_HOLDER_PID"

  run take_over_stale_run_lock "$stale"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Another dot run took the run lock"* ]] || false
  [ "$(cat "$DOT_RUN_LOCK_DIR/pid")" = "$LIVE_HOLDER_PID" ]
  [ ! -e "$DOT_RUN_LOCK_DIR.takeover" ]
}

@test "the same process keeps its own lock, as dot update does after exec" {
  (
    acquire_run_lock
    acquire_run_lock
    [ "$(cat "$DOT_RUN_LOCK_DIR/pid")" = "$$" ]
  )
}

@test "release leaves another process's lock alone" {
  write_lock 1
  release_run_lock
  [ -d "$DOT_RUN_LOCK_DIR" ]
}
