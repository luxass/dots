#!/usr/bin/env bats
# Component registry: the real component files, metadata validation, and
# --only/--skip selection.

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
}

teardown() {
  cleanup_dot_test
}

@test "every component in DOT_COMPONENT_ORDER is defined with install and check steps" {
  local name
  [ "${#DOT_COMPONENT_ORDER[@]}" -gt 0 ]
  [ "${DOT_COMPONENTS[*]}" = "${DOT_COMPONENT_ORDER[*]}" ]
  for name in "${DOT_COMPONENT_ORDER[@]}"; do
    declare -F "component_${name}_install" >/dev/null
    declare -F "component_${name}_check" >/dev/null
  done
}

@test "every file in lib/components is listed in DOT_COMPONENT_ORDER" {
  local file name
  for file in "$DOT_LIB_DIR"/components/*.sh; do
    name="$(basename "$file" .sh)"
    [[ " ${DOT_COMPONENT_ORDER[*]} " == *" $name "* ]] || {
      echo "components/$name.sh is not in DOT_COMPONENT_ORDER"
      return 1
    }
  done
}

@test "define_component rejects a bad requirement, name, or title" {
  run define_component good_name sometimes "Title"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid requirement 'sometimes'"* ]] || false

  run define_component Bad-Name required "Title"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Invalid component name"* ]] || false

  run define_component good_name required ""
  [ "$status" -eq 1 ]
  [[ "$output" == *"needs a title"* ]] || false
}

@test "update falls back to install when a component has no update step" {
  reset_components_for_test
  define_component stub_a optional "Stub A"
  component_stub_a_install() { :; }
  component_stub_a_check() { :; }

  [ "$(component_phase_function stub_a update)" = component_stub_a_install ]
  [ "$(component_phase_function stub_a check)" = component_stub_a_check ]
}

@test "--only and --skip select components, and unknown names fail" {
  reset_components_for_test
  define_component stub_a optional "A"
  define_component stub_b optional "B"
  define_component stub_c optional "C"

  select_components "stub_a,stub_b" "stub_b"
  component_is_selected stub_a
  assert_fails component_is_selected stub_b
  assert_fails component_is_selected stub_c

  run select_components "stub_typo" ""
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown component 'stub_typo' in --only"* ]] || false

  run select_components "" "bad-name"
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown component 'bad-name' in --skip"* ]] || false
}

@test "parse_component_option reads --only, --skip=, --dry-run, and -y" {
  DOT_OPTION_ONLY=""
  DOT_OPTION_SKIP=""

  parse_component_option --only rex,pi extra
  [ "$DOT_OPTION_SHIFT" -eq 2 ]
  parse_component_option --skip=fish
  [ "$DOT_OPTION_SHIFT" -eq 1 ]
  parse_component_option --dry-run
  [ "$DOT_DRY_RUN" = true ]
  parse_component_option -y
  [ "$DOT_YES" = true ]
  parse_component_option --not-ours
  [ "$DOT_OPTION_SHIFT" -eq 0 ]
  [ "$DOT_OPTION_ONLY" = "rex,pi" ]
  [ "$DOT_OPTION_SKIP" = fish ]

  run parse_component_option --only
  [ "$status" -eq 1 ]
}
