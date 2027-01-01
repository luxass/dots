#!/usr/bin/env bats
# Small Fish helpers: httpstatus, dns, uuid, ulid, tempd, and scratch, in a Fish that
# loads only the tracked functions.

setup() {
  load "../../tests/test-helpers"
  use_temporary_home
  FISH="$(command -v fish)" || skip "needs fish"
  FUNCTIONS="$DOT_TEST_ROOT/../stow/fish/.config/fish/functions"
  export TMPDIR="$DOT_TEST_TMP"
}

teardown() {
  cleanup_dot_test
}

# helper_fish CODE: run Fish code with the tracked functions.
helper_fish() {
  "$FISH" --no-config -c "set -p fish_function_path '$FUNCTIONS'; $1"
}

@test "httpstatus finds one code, a class, or a word, and lists all without an argument" {
  run helper_fish 'httpstatus 404'
  [ "$status" -eq 0 ]
  [ "$output" = "404 Not Found" ]

  run helper_fish 'httpstatus 3xx'
  output_has "300 Multiple Choices" "308 Permanent Redirect"
  output_lacks "404"

  run helper_fish 'httpstatus GATEWAY'
  [ "$output" = $'502 Bad Gateway\n504 Gateway Timeout' ]

  run helper_fish httpstatus
  output_has "100 Continue" "404 Not Found" "511 Network Authentication Required"
}

@test "httpstatus fails when nothing matches" {
  local query
  for query in 44 999 '"."' nonsense; do
    run helper_fish "httpstatus $query"
    [ "$status" -eq 1 ]
    output_has "nothing matches"
  done
}

# stub_dig OUTPUT STATUS: a dig that prints its arguments when OUTPUT is "arguments".
stub_dig() {
  mkdir -p "$DOT_TEST_TMP/bin"
  if [[ "$1" == arguments ]]; then
    printf '#!/bin/sh\necho "$@"\n' >"$DOT_TEST_TMP/bin/dig"
  else
    printf '#!/bin/sh\nprintf "%%s" "%s"\nexit %s\n' "$1" "$2" >"$DOT_TEST_TMP/bin/dig"
  fi
  chmod +x "$DOT_TEST_TMP/bin/dig"
  PATH="$DOT_TEST_TMP/bin:$PATH"
}

@test "dns asks dig for only the answer and passes the record type on" {
  stub_dig arguments
  run helper_fish 'dns example.com MX'
  [ "$status" -eq 0 ]
  [ "$output" = "+noall +answer example.com MX" ]
}

@test "dns fails with a message without a domain, without records, and when dig fails" {
  stub_dig "" 0
  run helper_fish dns
  [ "$status" -eq 1 ]
  output_has "Usage: dns"

  run helper_fish 'dns missing.example'
  [ "$status" -eq 1 ]
  output_has "no records found for missing.example"

  stub_dig "no servers could be reached" 9
  run helper_fish 'dns example.com'
  [ "$status" -eq 1 ]
  output_has "no servers could be reached"
}

@test "uuid prints a new lowercase UUID each time" {
  run helper_fish 'uuid; uuid'
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" =~ ^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$ ]] || false
  [ "${lines[0]}" != "${lines[1]}" ]
}

@test "uuid succeeds when uuidgen prints lowercase, as on Linux" {
  mkdir "$DOT_TEST_TMP/bin"
  printf '#!/bin/sh\necho 0a1b2c3d-0000-4000-8000-00000000000f\n' >"$DOT_TEST_TMP/bin/uuidgen"
  chmod +x "$DOT_TEST_TMP/bin/uuidgen"
  PATH="$DOT_TEST_TMP/bin:$PATH" run helper_fish uuid
  [ "$status" -eq 0 ]
  [ "$output" = 0a1b2c3d-0000-4000-8000-00000000000f ]
}

@test "ulid prints valid IDs that sort by time" {
  run helper_fish 'ulid; sleep 0.05; ulid'
  [ "$status" -eq 0 ]
  [[ "${lines[0]}" =~ ^[0-7][0-9A-HJKMNP-TV-Z]{25}$ ]] || false
  [[ "${lines[0]:0:10}" < "${lines[1]:0:10}" ]] || false
}

@test "tempd changes into a new empty directory" {
  run helper_fish 'tempd; pwd; count (command ls -A)'
  [ -d "${lines[0]}" ]
  [ "${lines[1]}" = "${lines[0]}" ]
  [ "${lines[2]}" = 0 ]
  [ "${lines[0]}" != "$PWD" ]
}

@test "scratch opens a new file in EDITOR, with its arguments" {
  # shellcheck disable=SC2016 # Fish expands these, not bash
  run helper_fish 'function my_editor; echo "opened $argv"; end; set -gx EDITOR "my_editor --wait"; scratch'
  [ "$status" -eq 0 ]
  [ -f "${lines[0]}" ]
  [ "${lines[1]}" = "opened --wait ${lines[0]}" ]
}
