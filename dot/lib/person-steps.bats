#!/usr/bin/env bats
# Person steps: probed, offered in order, waited for, and skippable.
# shellcheck disable=SC2329 # the person-step functions call the stubs by name

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  reset_components_for_test
  unset SSH_CONNECTION SSH_CLIENT SSH_TTY
  CALLS="$DOT_TEST_TMP/calls"
  : >"$CALLS"
  can_run_person_steps() { return 0; }
  confirm() { return 0; }
  # No test waits for a real key. An unexpected wait ends as a skip.
  read_person_step_key() { printf s; }

  define_component stub_plain optional "Plain"
  define_component stub_login optional "Login"
  component_stub_login_pending() { [[ -e "$DOT_TEST_TMP/login" ]] || echo "sign in"; }
  component_stub_login_finish() {
    echo login >>"$CALLS"
    touch "$DOT_TEST_TMP/login"
  }
}

teardown() {
  cleanup_dot_test
}

@test "a pending step is finished and no longer listed" {
  run run_person_steps
  [ "$status" -eq 0 ]
  [ "$(cat "$CALLS")" = login ]
  output_has "Login: done"
  output_lacks "Needs you"
}

@test "a step that is done is not offered" {
  touch "$DOT_TEST_TMP/login"
  run run_person_steps
  [ -z "$output" ]
  [ ! -s "$CALLS" ]
}

@test "steps are only listed when nobody can answer" {
  can_run_person_steps() { return 1; }
  run run_person_steps
  [ "$status" -eq 0 ]
  [ ! -s "$CALLS" ]
  output_has "Needs you" "stub_login" "sign in" "dot init --only stub_login"
}

@test "--yes never counts as a person" {
  load_dot_for_test
  # shellcheck source=person-steps.sh
  source "$DOT_LIB_DIR/person-steps.sh"
  DOT_YES=true
  assert_fails can_run_person_steps
}

@test "a declined step stays on the list" {
  confirm() { return 1; }
  run run_person_steps
  [ "$status" -eq 0 ]
  [ ! -s "$CALLS" ]
  output_has "Needs you" "stub_login"
}

@test "r runs the finish step again and s skips it" {
  component_stub_login_finish() { echo login >>"$CALLS"; }
  read_person_step_key() {
    if [[ "$(grep -c login "$CALLS")" -eq 1 ]]; then printf r; else printf s; fi
  }
  run run_person_steps
  [ "$status" -eq 0 ]
  [ "$(grep -c login "$CALLS")" -eq 2 ]
  output_has "Needs you" "stub_login"
}

@test "a new reason runs the finish step again" {
  component_stub_login_pending() {
    case "$(grep -c login "$CALLS")" in
      0) echo "sign in" ;;
      1) echo "approve this Mac" ;;
    esac
  }
  component_stub_login_finish() { echo login >>"$CALLS"; }
  run run_person_steps
  [ "$(grep -c login "$CALLS")" -eq 2 ]
  output_has "approve this Mac" "Login: done"
}

@test "a probe that fails is listed as unknown, never as done" {
  component_stub_login_pending() {
    echo "service is down"
    return 1
  }
  component_stub_login_finish() { echo login >>"$CALLS"; }
  run run_person_steps
  [ "$status" -eq 0 ]
  # A finish step that succeeds is not repeated just because the probe cannot tell.
  [ "$(grep -c login "$CALLS")" -eq 1 ]
  output_has "result is unknown" "Needs you" "could not check: service is down"
  output_lacks "Login: done"
}

@test "a finish step that fails after the sign-in is not reported as done" {
  component_stub_login_finish() {
    touch "$DOT_TEST_TMP/login"
    return 1
  }
  run run_person_steps
  [ "$status" -eq 0 ]
  output_has "That did not finish"
  output_lacks "Login: done"
}

@test "a desktop step never runs over SSH and stays on the list" {
  unset -f component_stub_login_finish
  component_stub_login_finish_on_desktop() {
    echo login >>"$CALLS"
    touch "$DOT_TEST_TMP/login"
  }
  SSH_CONNECTION=remote run run_person_steps
  [ "$status" -eq 0 ]
  [ ! -s "$CALLS" ]
  output_has "not over SSH" "Needs you"

  run run_person_steps
  [ "$(cat "$CALLS")" = login ]
}

@test "steps follow --only and --skip" {
  select_components "" stub_login
  collect_person_steps
  run print_person_steps
  [ -z "$output" ]
}

@test "run_with_time_limit keeps output and status, and stops a slow command" {
  answer() {
    echo hello
    return 3
  }
  run run_with_time_limit 5 answer
  [ "$status" -eq 3 ]
  [ "$output" = hello ]

  run run_with_time_limit 1 sleep 30
  [ "$status" -eq 124 ]
}

@test "every component with a pending step has exactly one finish step" {
  run /bin/bash -c '
    source "$1"
    for name in "${DOT_COMPONENT_ORDER[@]}"; do
      declare -F "component_${name}_pending" >/dev/null && expected=1 || expected=0
      found=0
      for step in finish finish_on_desktop; do
        if declare -F "component_${name}_$step" >/dev/null; then found=$((found + 1)); fi
      done
      [[ "$found" == "$expected" ]] || { echo "$name: $found finish steps"; exit 1; }
    done
  ' _ "$DOT_TEST_BIN"
  [ "$status" -eq 0 ]
}
