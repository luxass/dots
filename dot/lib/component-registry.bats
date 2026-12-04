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

@test "every file in lib/components is a listed component or a part of one" {
  local file name
  for file in "$DOT_LIB_DIR"/components/*.sh; do
    name="$(basename "$file" .sh)"
    # <component>-<part>.sh is a part: component names never contain a dash.
    name="${name%%-*}"
    [[ " ${DOT_COMPONENT_ORDER[*]} " == *" $name "* ]] || {
      echo "components/$(basename "$file") does not belong to a component in DOT_COMPONENT_ORDER"
      return 1
    }
  done
}

@test "every part of a component is sourced by the component's file" {
  local file part component
  for file in "$DOT_LIB_DIR"/components/*-*.sh; do
    # Without any part the pattern stays as it is and names no file.
    [ -e "$file" ] || continue
    part="$(basename "$file")"
    component="${part%%-*}"
    grep -qF "source \"\$DOT_LIB_DIR/components/$part\"" "$DOT_LIB_DIR/components/$component.sh" || {
      echo "components/$component.sh does not source $part"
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

@test "select_components with empty lists selects every component" {
  reset_components_for_test
  define_component stub_a optional "A"
  define_component stub_b optional "B"

  select_components stub_a ""
  select_components "" ""
  component_is_selected stub_a
  component_is_selected stub_b
}

@test "parse_component_options reads --only, --skip, and --dry-run, and keeps the other arguments" {
  parse_component_options --only rex,pi --no-pull --skip=fish --dry-run --only=git extra

  [ "$DOT_ONLY_COMPONENTS" = " rex pi git " ]
  [ "$DOT_SKIP_COMPONENTS" = " fish " ]
  [ "$DOT_DRY_RUN" = true ]
  [ "${DOT_UNPARSED_ARGS[*]}" = "--no-pull extra" ]
  component_is_selected git
  assert_fails component_is_selected fish
  assert_fails component_is_selected stow
}

@test "parse_component_options without filters selects every component and forgets earlier filters" {
  parse_component_options --only rex
  parse_component_options

  [ -z "$DOT_ONLY_COMPONENTS" ]
  [ "${#DOT_UNPARSED_ARGS[@]}" -eq 0 ]
  component_is_selected stow
}

@test "an --only or --skip list without names fails instead of selecting everything" {
  local list
  for list in "" "," " " ", ,"; do
    run parse_component_options "--only=$list"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Option --only needs a comma-separated list of components"* ]] || false

    run parse_component_options --skip "$list"
    [ "$status" -eq 1 ]
    [[ "$output" == *"Option --skip needs a comma-separated list of components"* ]] || false
  done

  run parse_component_options --only
  [ "$status" -eq 1 ]
  [[ "$output" == *"Option --only needs a comma-separated list of components"* ]] || false
}

@test "a component list splits on commas and spaces and never expands globs" {
  cd "$DOT_LIB_DIR"
  parse_component_options --only "stow, skills"
  [ "$DOT_ONLY_COMPONENTS" = " stow skills " ]

  run parse_component_options --only '*'
  [ "$status" -eq 1 ]
  [[ "$output" == *"Unknown component '*' in --only"* ]] || false
}
