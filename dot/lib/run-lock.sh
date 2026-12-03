# shellcheck shell=bash
# Run lock: only one `dot init` or `dot update` runs at a time on this machine.
# A directory is the lock, because mkdir is atomic and macOS has no flock.
# The holder's PID is in DOT_RUN_LOCK_DIR/pid.

DOT_RUN_LOCK_DIR="${DOT_RUN_LOCK_DIR:-$STATE_DIR/run.lock}"

# run_lock_holder: print the PID in the lock, or nothing.
run_lock_holder() {
  cat "$DOT_RUN_LOCK_DIR/pid" 2>/dev/null || true
}

# acquire_run_lock: take the run lock or fail. It is released when dot exits.
# `dot update` re-executes itself after a pull. exec keeps the PID, so the new
# process finds its own PID in the lock and keeps it.
acquire_run_lock() {
  local holder

  mkdir -p "$(dirname "$DOT_RUN_LOCK_DIR")" || return 1
  if mkdir "$DOT_RUN_LOCK_DIR" 2>/dev/null; then
    printf '%s\n' "$$" >"$DOT_RUN_LOCK_DIR/pid" || return 1
  else
    holder="$(run_lock_holder)"
    if [[ "$holder" != "$$" ]]; then
      if [[ -z "$holder" ]] || kill -0 "$holder" 2>/dev/null; then
        print_error "Another dot run holds the run lock (pid ${holder:-unknown}): $(pretty_path "$DOT_RUN_LOCK_DIR")"
        print_info "If no dot run is active, remove that directory and try again"
        return 1
      fi
      take_over_stale_run_lock "$holder" || return 1
    fi
  fi
  trap release_run_lock EXIT
}

# take_over_stale_run_lock HOLDER: replace the lock that the dead process
# HOLDER left. Two runs can both see the same dead PID, and the slower one
# must not remove the lock the faster one just took. So a second directory
# guards the takeover, and inside it the lock must still name HOLDER.
take_over_stale_run_lock() {
  local holder="$1" guard="$DOT_RUN_LOCK_DIR.takeover" status=1

  if ! mkdir "$guard" 2>/dev/null; then
    print_error "Another dot run is taking over a stale run lock: $(pretty_path "$guard")"
    print_info "If no dot run is active, remove that directory and try again"
    return 1
  fi
  if [[ "$(run_lock_holder)" != "$holder" ]]; then
    print_error "Another dot run took the run lock: $(pretty_path "$DOT_RUN_LOCK_DIR")"
  else
    print_warning "Removing a stale dot run lock left by pid $holder"
    if rm -rf "$DOT_RUN_LOCK_DIR" && mkdir "$DOT_RUN_LOCK_DIR" 2>/dev/null \
      && printf '%s\n' "$$" >"$DOT_RUN_LOCK_DIR/pid"; then
      status=0
    else
      print_error "Another dot run took the run lock: $(pretty_path "$DOT_RUN_LOCK_DIR")"
    fi
  fi
  rmdir "$guard" || status=1
  return "$status"
}

# release_run_lock: remove the run lock if this process holds it.
release_run_lock() {
  if [[ "$(run_lock_holder)" == "$$" ]]; then
    rm -rf "$DOT_RUN_LOCK_DIR"
  fi
}
