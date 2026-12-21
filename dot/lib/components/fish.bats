#!/usr/bin/env bats
# Fish configuration: where conf.d/starship.fish caches Starship's init script,
# and how conf.d/linux.fish selects the SSH agent and aliases. Fake commands and a
# temporary HOME keep the real cache and tools untouched.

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

# Use a socket with no listener. Never contact an SSH agent.
make_agent_socket() {
  command -v python3 >/dev/null || skip "needs python3 for a Unix socket"
  mkdir -p "$HOME/.1password"
  (cd "$HOME" && python3 -c 'import socket; socket.socket(socket.AF_UNIX).bind(".1password/agent.sock")')
}

linux_fish_agent() {
  local linux_conf="$DOT_TEST_ROOT/../stow/fish/.config/fish/conf.d/linux.fish"
  # shellcheck disable=SC2016 # Fish expands $argv and $SSH_AUTH_SOCK
  env -u SSH_CONNECTION -u SSH_CLIENT -u SSH_AUTH_SOCK -u XDG_SESSION_TYPE "$@" \
    "$FISH" --no-config --interactive -c 'source $argv[1]; echo "$SSH_AUTH_SOCK"' "$linux_conf" </dev/null
}

@test "linux.fish uses the 1Password socket on a desktop without another agent" {
  [ -z "$(linux_fish_agent XDG_SESSION_TYPE=wayland)" ]
  make_agent_socket
  [ "$(linux_fish_agent XDG_SESSION_TYPE=wayland)" = "$HOME/.1password/agent.sock" ]
  [ "$(linux_fish_agent XDG_SESSION_TYPE=x11 SSH_AUTH_SOCK=/other)" = /other ]
  [ -z "$(linux_fish_agent XDG_SESSION_TYPE=tty)" ]
}

@test "linux.fish keeps forwarded agents and never falls back to the desktop over SSH" {
  make_agent_socket
  [ "$(linux_fish_agent XDG_SESSION_TYPE=wayland SSH_CONNECTION=remote SSH_AUTH_SOCK=/forwarded)" = /forwarded ]
  [ -z "$(linux_fish_agent XDG_SESSION_TYPE=wayland SSH_CONNECTION=remote)" ]
  [ -z "$(linux_fish_agent XDG_SESSION_TYPE=x11 SSH_CLIENT=remote)" ]
}

# linux_fish_aliases: the aliases conf.d/linux.fish defines in an interactive
# Fish whose PATH holds only the fake commands and id, which linux.fish also
# runs. The system directories stay off PATH: on Arch they hold the real bat and fd.
linux_fish_aliases() {
  local linux_conf="$DOT_TEST_ROOT/../stow/fish/.config/fish/conf.d/linux.fish"
  ln -sf "$(command -v id)" "$FAKE_BIN/id"
  # shellcheck disable=SC2016 # Fish expands $argv, not bash
  PATH="$FAKE_BIN" "$FISH" --no-config --interactive \
    -c 'source $argv[1]; for name in bat fd; if functions -q $name; echo $name; end; end' \
    "$linux_conf" </dev/null
}

# make_fake_command NAME: an executable NAME in the fake bin directory.
make_fake_command() {
  printf '#!/bin/sh\n' >"$FAKE_BIN/$1"
  chmod +x "$FAKE_BIN/$1"
}

@test "linux.fish aliases bat and fd to the Debian names when only those exist" {
  make_fake_command batcat
  make_fake_command fdfind

  [ "$(linux_fish_aliases)" = $'bat\nfd' ]
}

@test "linux.fish adds no aliases where bat and fd have their usual names, as on Arch" {
  make_fake_command bat
  make_fake_command fd
  make_fake_command batcat
  make_fake_command fdfind

  [ -z "$(linux_fish_aliases)" ]
}
