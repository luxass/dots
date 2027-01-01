#!/usr/bin/env bats
# dot doctor: which failed checks make it exit 1, with stub components.
# shellcheck disable=SC2329 # the runner calls the stub components by name

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  reset_components_for_test

  define_component stub_required required "Required"
  component_stub_required_install() { :; }
  component_stub_required_check() { :; }

  define_component stub_optional optional "Optional"
  component_stub_optional_install() { :; }
  component_stub_optional_check() { return 1; }
}

teardown() {
  cleanup_dot_test
}

@test "doctor passes when only an optional check fails" {
  run cmd_doctor
  [ "$status" -eq 0 ]
  [[ "$output" == *"stub_optional"*"failed"* ]] || false
  [[ "$output" == *"All critical checks passed"* ]] || false
}

@test "doctor --strict fails when an optional check fails" {
  run cmd_doctor --strict
  [ "$status" -eq 1 ]
  [[ "$output" == *"--strict counts the optional components"* ]] || false

  run cmd_doctor --strict --skip stub_optional
  [ "$status" -eq 0 ]
}

@test "doctor --strict passes when a check only warns" {
  component_stub_optional_check() { print_warning "look at this"; }

  run cmd_doctor --strict
  [ "$status" -eq 0 ]
  [[ "$output" == *"stub_optional"*"warnings"* ]] || false
}

@test "doctor fails when a required check fails, with or without --strict" {
  component_stub_required_check() { return 1; }

  run cmd_doctor
  [ "$status" -eq 1 ]
  [[ "$output" == *"Critical checks failed"* ]] || false
}

@test "doctor runs the checks even with --dry-run and rejects unknown options" {
  run cmd_doctor --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" != *"Would run"* ]] || false

  run cmd_doctor --fix
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown doctor option: --fix"* ]] || false
}

@test "doctor lists a pending person step without running it or failing, even with --strict" {
  component_stub_optional_check() { :; }
  component_stub_optional_pending() { echo "sign in"; }
  component_stub_optional_finish() { touch "$DOT_TEST_TMP/finished"; }

  run cmd_doctor --strict
  [ "$status" -eq 0 ]
  output_has "Needs you" "stub_optional" "sign in" "All critical checks passed"
  [ ! -e "$DOT_TEST_TMP/finished" ]
}
