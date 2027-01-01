# shellcheck shell=bash
# Person steps: sign-ins and permissions that only a person can complete.
# A component declares one with two functions in its own file:
#   component_<name>_pending   read-only probe; never prompts or opens anything
#       prints a reason, returns 0    the step still needs a person
#       prints nothing, returns 0     done, or the tool is not installed
#       returns non-zero              could not check; may print why
#   component_<name>_finish    runs the sign-in or opens the right window
# Name the second one component_<name>_finish_on_desktop when it needs this
# machine's own screen; it is then never run over SSH.
# dot init offers the steps after installing. dot doctor only lists them.

# Steps that are not done, filled by collect_person_steps. Parallel arrays.
PERSON_STEP_NAMES=()
PERSON_STEP_REASONS=()
# Result of the last probe_person_step: done, pending, or unknown.
PERSON_STEP_STATE=""
PERSON_STEP_REASON=""
PERSON_STEP_POLL_SECONDS=3

# run_with_time_limit SECONDS COMMAND...: stop COMMAND and return 124 when it
# takes too long. Not every supported macOS has `timeout`, and `timeout` cannot
# run a shell function.
run_with_time_limit() {
  local limit="$1" pid deadline
  shift
  "$@" &
  pid=$!
  deadline=$((SECONDS + limit))
  while kill -0 "$pid" 2>/dev/null; do
    if [[ "$SECONDS" -ge "$deadline" ]]; then
      kill "$pid" 2>/dev/null || true
      wait "$pid" 2>/dev/null || true
      return 124
    fi
    sleep 0.1
  done
  wait "$pid"
}

# has_desktop_session: this shell runs on the machine's own graphical session.
has_desktop_session() {
  [[ -z "${SSH_CONNECTION:-}${SSH_TTY:-}${SSH_CLIENT:-}" ]] || return 1
  is_macos || [[ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}" ]]
}

# can_run_person_steps: a person is at the terminal. --yes cannot sign in to
# anything, so with it the steps are only listed.
can_run_person_steps() {
  [[ "$DOT_YES" != true && -t 0 && -t 1 ]]
}

# probe_person_step NAME: set PERSON_STEP_STATE and PERSON_STEP_REASON.
probe_person_step() {
  if PERSON_STEP_REASON="$("component_$1_pending" </dev/null 2>/dev/null)"; then
    PERSON_STEP_STATE=pending
    [[ -n "$PERSON_STEP_REASON" ]] || PERSON_STEP_STATE="done"
  else
    PERSON_STEP_STATE=unknown
    PERSON_STEP_REASON="could not check${PERSON_STEP_REASON:+: $PERSON_STEP_REASON}"
  fi
}

# collect_person_steps: probe every selected component that declares a step.
collect_person_steps() {
  local name

  PERSON_STEP_NAMES=()
  PERSON_STEP_REASONS=()
  for name in ${DOT_COMPONENTS[@]+"${DOT_COMPONENTS[@]}"}; do
    component_is_selected "$name" || continue
    declare -F "component_${name}_pending" >/dev/null || continue
    probe_person_step "$name"
    [[ "$PERSON_STEP_STATE" != "done" ]] || continue
    PERSON_STEP_NAMES+=("$name")
    PERSON_STEP_REASONS+=("$PERSON_STEP_REASON")
  done
}

# print_person_steps: list what collect_person_steps found, if anything.
print_person_steps() {
  local index width

  [[ "${#PERSON_STEP_NAMES[@]}" -gt 0 ]] || return 0
  width="$(component_name_width)"
  print_header "Needs you"
  for index in "${!PERSON_STEP_NAMES[@]}"; do
    printf "  %s %-${width}s %s\n" "${YELLOW}·${RESET}" "${PERSON_STEP_NAMES[$index]}" "${PERSON_STEP_REASONS[$index]}"
  done
  print_info "Run 'dot init --only $(printf '%s\n' "${PERSON_STEP_NAMES[@]}" | paste -sd ',' -)' in a terminal to go through these"
}

# read_person_step_key: print the key pressed within the poll interval, if any.
read_person_step_key() {
  local key=""
  read -r -s -n 1 -t "$PERSON_STEP_POLL_SECONDS" key || true
  printf '%s' "$key"
}

# wait_for_person_step NAME REASON: poll until the step is done (returns 0), the
# person skips it (1), or the finish step should run again (2), because of the
# r key or because a different thing is needed now. A probe that fails for a
# moment does not end the wait.
wait_for_person_step() {
  local name="$1" reason="$2"

  while true; do
    case "$PERSON_STEP_STATE" in
      done) return 0 ;;
      pending) [[ "$PERSON_STEP_REASON" == "$reason" ]] || return 2 ;;
    esac
    case "$(read_person_step_key)" in
      s | S) return 1 ;;
      r | R) return 2 ;;
    esac
    probe_person_step "$name"
  done
}

# run_person_step NAME REASON: offer one step and wait for its result.
run_person_step() {
  local name="$1" reason="$2" finish="component_$1_finish" finished wait_status

  print_section "$(component_title "$name") ($name)"
  print_info "$reason"
  if declare -F "${finish}_on_desktop" >/dev/null; then
    finish="${finish}_on_desktop"
    if ! has_desktop_session; then
      print_info "Do this on the machine's own screen, not over SSH"
      return 0
    fi
  fi
  confirm "Do this now?" y || return 0

  while true; do
    finished=true
    "$finish" || finished=false
    [[ "$finished" == true ]] || print_warning "That did not finish"
    probe_person_step "$name"

    if [[ "$PERSON_STEP_STATE" == unknown && "$finished" == true ]]; then
      print_info "Finished, but the result is unknown: $PERSON_STEP_REASON"
      return 0
    fi
    if [[ "$PERSON_STEP_STATE" != "done" ]]; then
      print_info "Waiting: $PERSON_STEP_REASON (r: try again, s: skip)"
    fi
    wait_status=0
    wait_for_person_step "$name" "$reason" || wait_status=$?
    case "$wait_status" in
      0)
        [[ "$finished" == false ]] || print_success "$(component_title "$name"): done"
        return 0
        ;;
      1) return 0 ;;
    esac
    [[ "$PERSON_STEP_STATE" != pending ]] || reason="$PERSON_STEP_REASON"
  done
}

# run_person_steps: offer every step that is not done, then list what is left.
run_person_steps() {
  local index

  collect_person_steps
  if [[ "${#PERSON_STEP_NAMES[@]}" -gt 0 ]] && can_run_person_steps; then
    print_header "Sign-ins and permissions (${#PERSON_STEP_NAMES[@]})"
    for index in "${!PERSON_STEP_NAMES[@]}"; do
      run_person_step "${PERSON_STEP_NAMES[$index]}" "${PERSON_STEP_REASONS[$index]}"
    done
    collect_person_steps
  fi
  print_person_steps
}
