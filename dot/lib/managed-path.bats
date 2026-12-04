#!/usr/bin/env bats
# The PATH order dot shares with Fish, and a preinstalled pi in ~/.local/bin
# like the one on exe.dev's exeuntu image.
# shellcheck disable=SC2030,SC2031 # bats runs each test in its own subshell

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  LOCAL_BIN="$HOME/.local/bin"
  MANAGED_BIN="$PNPM_HOME/bin"
  mkdir -p "$LOCAL_BIN" "$MANAGED_BIN" "$HOME/.local/pi"
}

teardown() {
  cleanup_dot_test
}

# make_stub PATH OUTPUT: an executable that prints OUTPUT.
make_stub() {
  printf '#!/bin/sh\necho %s\n' "$2" >"$1"
  chmod +x "$1"
}

# preinstall_exeuntu_pi: ~/.local/pi/pi linked as ~/.local/bin/pi.
preinstall_exeuntu_pi() {
  make_stub "$HOME/.local/pi/pi" exeuntu-pi
  ln -s "$HOME/.local/pi/pi" "$LOCAL_BIN/pi"
}

@test "path_prepend moves an entry to the front and keeps the rest in order" {
  local PATH="/a:/b/:/c::/d"
  path_prepend /b
  [ "$PATH" = "/b:/a:/c::/d" ]
  path_prepend /e
  [ "$PATH" = "/e:/b:/a:/c::/d" ]
}

@test "export_managed_paths puts PNPM_HOME/bin first, then ~/.local/bin, every time" {
  PATH="$LOCAL_BIN:/usr/bin:/bin:$MANAGED_BIN"
  export_managed_paths
  [ "$PATH" = "$MANAGED_BIN:$LOCAL_BIN:/usr/bin:/bin" ]
  export_managed_paths
  [ "$PATH" = "$MANAGED_BIN:$LOCAL_BIN:/usr/bin:/bin" ]
}

@test "the rust component adds cargo's bin directory after the managed directories" {
  # dot_main sets the managed order once; no component may put anything before it.
  PATH="/usr/bin:/bin"
  export_managed_paths
  rust_export_path
  rust_export_path
  [ "$PATH" = "$MANAGED_BIN:$LOCAL_BIN:/usr/bin:/bin:$HOME/.cargo/bin" ]
}

@test "no component changes PATH except through the managed order" {
  # rust.sh appends cargo's bin directory (the test above); nothing else may edit PATH.
  local assignments
  assignments="$(grep -nE '(^|[[:space:]])(export )?PATH=' "$DOT_LIB_DIR"/components/*.sh \
    | grep -v 'components/rust.sh:' || true)"
  [ -z "$assignments" ] || {
    echo "$assignments"
    return 1
  }
}

@test "caller_path_has asks about the PATH dot started with" {
  DOT_CALLER_PATH="/usr/bin:/bin"
  PATH="/usr/bin:/bin"
  export_managed_paths
  assert_fails caller_path_has "$LOCAL_BIN"
  caller_path_has /usr/bin
}

@test "a preinstalled pi earlier on PATH does not stop the managed pi install" {
  local command
  preinstall_exeuntu_pi
  for command in pnpm node npx cf coderabbit; do
    make_stub "$MANAGED_BIN/$command" "managed-$command"
  done
  make_stub "$MANAGED_BIN/npm" "$NPM_RUNTIME_VERSION.0.0"
  # sfw installs pnpm globals; here it creates the managed pi.
  cat >"$MANAGED_BIN/sfw" <<EOF
#!/bin/sh
[ "\$*" = "pnpm add -g @earendil-works/pi-coding-agent" ] || exit 1
printf '#!/bin/sh\necho managed-pi\n' >"$MANAGED_BIN/pi"
chmod +x "$MANAGED_BIN/pi"
EOF
  chmod +x "$MANAGED_BIN/sfw"
  PATH="$LOCAL_BIN:/usr/bin:/bin:$MANAGED_BIN"
  export_managed_paths

  run pnpm_install_globals

  [ "$status" -eq 0 ]
  [[ "$output" == *"pi at ~/.local/bin/pi was not installed by dot; it stays"* ]] || false
  [[ "$output" == *"pi installed"* ]] || false
  [ "$(pi)" = managed-pi ]
  [ "$(readlink "$LOCAL_BIN/pi")" = "$HOME/.local/pi/pi" ]
  [ "$("$HOME/.local/pi/pi")" = exeuntu-pi ]
}

@test "doctor accepts the managed pi and names the preinstalled one it shadows" {
  local command
  preinstall_exeuntu_pi
  for command in pnpm node npm npx sfw pi; do
    make_stub "$MANAGED_BIN/$command" "managed-$command"
  done
  PATH="$LOCAL_BIN:/usr/bin:/bin"
  export_managed_paths

  run pnpm_check_origins

  [ "$status" -eq 0 ]
  [[ "$output" == *"pi resolves from PNPM_HOME"* ]] || false
  [[ "$output" == *"Another pi at ~/.local/bin/pi is not managed by dot"* ]] || false
  [ -L "$LOCAL_BIN/pi" ]
}

@test "Fish config sets the same order as dot" {
  local fish conf="$DOTFILES_DIR/stow/fish/.config/fish/conf.d" fish_result
  fish="$(command -v fish)" || skip "needs fish"
  preinstall_exeuntu_pi
  make_stub "$MANAGED_BIN/pi" managed-pi

  # shellcheck disable=SC2016 # Fish expands these, not bash
  fish_result="$(PATH="$LOCAL_BIN:/usr/bin:/bin:$MANAGED_BIN" "$fish" --no-config -c '
    set -g GOPATH $HOME/go
    source $argv[1]/paths.fish
    source $argv[1]/pnpm.fish
    printf "%s\n" $PATH[1..2] (command -s pi)
  ' "$conf")"

  [ "$fish_result" = "$MANAGED_BIN"$'\n'"$LOCAL_BIN"$'\n'"$MANAGED_BIN/pi" ]
}
