#!/usr/bin/env bats
# Fish configuration: where conf.d/starship.fish caches Starship's init script.
# A fake starship and a temporary HOME keep the real cache untouched.

setup() {
  load "../../tests/test-helpers"
  use_temporary_home
  FISH="$(command -v fish)" || skip "needs fish"
  STARSHIP_CONF="$DOT_TEST_ROOT/../stow/fish/.config/fish/conf.d/starship.fish"
  FAKE_BIN="$DOT_TEST_TMP/bin"
  mkdir -p "$FAKE_BIN"
  cat >"$FAKE_BIN/starship" <<'EOF'
#!/bin/sh
echo 'function fish_prompt; starship prompt; end'
EOF
  chmod +x "$FAKE_BIN/starship"
}

teardown() {
  cleanup_dot_test
}

# fish_has_cache_dir: this Fish sets __fish_cache_dir itself (Fish 4 does;
# Ubuntu 24.04's Fish 3.7 does not). Fish 4 makes it read-only.
fish_has_cache_dir() {
  "$FISH" --no-config -c 'set -q __fish_cache_dir'
}

# load_starship_conf [VAR=VALUE...]: source starship.fish in an interactive
# Fish with the fake starship first on PATH.
load_starship_conf() {
  # shellcheck disable=SC2016 # Fish expands $argv, not bash
  env "$@" PATH="$FAKE_BIN:$PATH" "$FISH" --no-config --interactive \
    -c 'source $argv[1]' "$STARSHIP_CONF" </dev/null
}

@test "starship.fish caches in __fish_cache_dir when Fish sets it" {
  fish_has_cache_dir || skip "this Fish does not set __fish_cache_dir"
  load_starship_conf XDG_CACHE_HOME="$DOT_TEST_TMP/xdg-cache"
  [ -s "$DOT_TEST_TMP/xdg-cache/fish/starship_init.fish" ]
}

@test "starship.fish falls back to XDG_CACHE_HOME/fish, then ~/.cache/fish" {
  fish_has_cache_dir && skip "this Fish sets __fish_cache_dir"
  load_starship_conf XDG_CACHE_HOME="$DOT_TEST_TMP/xdg-cache"
  [ -s "$DOT_TEST_TMP/xdg-cache/fish/starship_init.fish" ]

  load_starship_conf -u XDG_CACHE_HOME
  [ -s "$HOME/.cache/fish/starship_init.fish" ]
}
