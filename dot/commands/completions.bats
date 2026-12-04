#!/usr/bin/env bats

setup() {
  load "../tests/test-helpers"
  use_temporary_home
}

teardown() {
  cleanup_dot_test
}

@test "dot completions prints every command and its help summary as tab-separated text" {
  local summary expected
  # shellcheck source=../bin/dot
  source "$DOT_TEST_BIN"
  expected="$(for summary in "${DOT_COMMAND_SUMMARIES[@]}"; do
    printf '%s\t%s\n' "${summary%%|*}" "${summary#*|}"
  done)"

  run "$DOT_TEST_BIN" completions
  [ "$status" -eq 0 ]
  [ "$output" = "$expected" ]

  run "$DOT_TEST_BIN" completions unexpected
  [ "$status" -ne 0 ]
}

fish_dot_candidates() {
  local completions="$DOT_TEST_ROOT/../stow/fish/.config/fish/completions/dot.fish"
  # shellcheck disable=SC2016 # Fish expands its own argv.
  fish --no-config -c 'source "$argv[1]"; complete -C "$argv[2]"' "$completions" "$1"
}

@test "Fish completes dot and dot help commands from the generated candidates" {
  command -v fish >/dev/null || skip "Fish is not installed"
  mkdir "$HOME/bin"
  ln -s "$DOT_TEST_BIN" "$HOME/bin/dot"
  export PATH="$HOME/bin:$PATH"

  run fish_dot_candidates 'dot '
  [ "$status" -eq 0 ]
  [[ "$output" == *$'completions\tPrint Fish command completions'* ]] || false
  [[ "$output" == *$'edit\tOpen the dotfiles repository in $EDITOR'* ]] || false

  run fish_dot_candidates 'dot help comp'
  [ "$status" -eq 0 ]
  [[ "$output" == *$'components\tList components in run order'* ]] || false
  [[ "$output" == *$'completions\tPrint Fish command completions'* ]] || false

  run fish_dot_candidates 'dot update --only '
  [ "$status" -eq 0 ]
  [[ "$output" == *$'rex\tOnly these components (comma-separated)'* ]] || false
}
