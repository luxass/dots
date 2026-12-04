#!/usr/bin/env bats
# macOS settings: a stub `defaults` keeps values in a temporary folder and a stub
# `killall` records restarts, so these tests never change the real Mac.

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test

  export DEFAULTS_STORE="$DOT_TEST_TMP/defaults" RESTART_LOG="$DOT_TEST_TMP/restarts"
  conf="$DOT_TEST_TMP/defaults.conf"
  mkdir -p "$DEFAULTS_STORE" "$DOT_TEST_TMP/bin"
  : >"$RESTART_LOG"

  # read DOMAIN KEY prints the value (bools as 1/0, like macOS); write DOMAIN KEY
  # -TYPE VALUE stores it unless a .locked file says a profile manages the key.
  cat >"$DOT_TEST_TMP/bin/defaults" <<'STUB'
#!/bin/bash
file="$DEFAULTS_STORE/$2.$3"
case "$1" in
  read) [[ -f "$file" ]] && cat "$file" ;;
  write)
    [[ -f "$file.locked" ]] && exit 0
    value="$5"
    if [[ "$4" == -bool ]]; then
      case "$value" in true) value=1 ;; false) value=0 ;; esac
    fi
    printf '%s\n' "$value" >"$file"
    printf 'write %s %s\n' "$2" "$3" >>"$DEFAULTS_STORE/writes"
    ;;
  *) exit 1 ;;
esac
STUB
  cat >"$DOT_TEST_TMP/bin/killall" <<'STUB'
#!/bin/bash
printf '%s\n' "$1" >>"$RESTART_LOG"
STUB
  chmod +x "$DOT_TEST_TMP/bin/defaults" "$DOT_TEST_TMP/bin/killall"
  PATH="$DOT_TEST_TMP/bin:$PATH"

  cat >"$conf" <<'EOF'
# comment
com.apple.dock    tilesize      float   35
com.apple.dock    show-recents  bool    false
com.apple.finder  ShowPathbar   bool    true
NSGlobalDomain    KeyRepeat     float   2

com.apple.screencapture  location  string  /tmp/My Shots/
EOF
}

teardown() {
  cleanup_dot_test
}

# set_current DOMAIN KEY VALUE: what the stub defaults reports today.
set_current() {
  printf '%s\n' "$3" >"$DEFAULTS_STORE/$1.$2"
}

writes() {
  [[ -f "$DEFAULTS_STORE/writes" ]] && cat "$DEFAULTS_STORE/writes"
}

@test "every differing setting is written, including strings with spaces" {
  run macos_defaults_apply "$conf"
  [ "$status" -eq 0 ]
  [ "$(cat "$DEFAULTS_STORE/com.apple.dock.tilesize")" = 35 ]
  [ "$(cat "$DEFAULTS_STORE/com.apple.dock.show-recents")" = 0 ]
  [ "$(cat "$DEFAULTS_STORE/com.apple.screencapture.location")" = "/tmp/My Shots/" ]
  [[ "$output" == *"Applied 5 macOS setting(s)"* ]] || false
}

@test "values that already match are not written, even in another spelling" {
  set_current com.apple.dock tilesize 35.0
  set_current com.apple.dock show-recents 0
  set_current com.apple.finder ShowPathbar 1
  set_current NSGlobalDomain KeyRepeat 2
  set_current com.apple.screencapture location "/tmp/My Shots/"

  run macos_defaults_apply "$conf"
  [ "$status" -eq 0 ]
  [ -z "$(writes)" ]
  [ ! -s "$RESTART_LOG" ]
  [[ "$output" == *"already match"* ]] || false
}

@test "integers are decimal: leading zeros never read as octal" {
  [ "$(macos_defaults_normalize int 010)" = 10 ]
  [ "$(macos_defaults_normalize int 08)" = 8 ]
  [ "$(macos_defaults_normalize int -08)" = -8 ]
  [ "$(macos_defaults_normalize int -0)" = 0 ]
  [ "$(macos_defaults_normalize int 42)" = 42 ]
  assert_fails macos_defaults_normalize int 4.2
  assert_fails macos_defaults_normalize int 0x10

  # A written 010 matches the 10 that macOS reports, so nothing is rewritten.
  printf 'com.apple.dock  autohide-delay-ticks  int  010\n' >"$conf"
  set_current com.apple.dock autohide-delay-ticks 10
  run macos_defaults_apply "$conf"
  [ "$status" -eq 0 ]
  [ -z "$(writes)" ]
}

@test "only the apps whose settings changed restart, once each; keyboard asks for a logout" {
  set_current com.apple.finder ShowPathbar 1
  set_current com.apple.screencapture location "/tmp/My Shots/"

  run macos_defaults_apply "$conf"
  [ "$(sort "$RESTART_LOG" | tr '\n' ' ')" = "Dock " ]
  [[ "$output" == *"log out and back in"* ]] || false
}

@test "a setting a configuration profile locks is a warning, not a failure" {
  touch "$DEFAULTS_STORE/com.apple.dock.tilesize.locked"

  run macos_defaults_apply "$conf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"com.apple.dock tilesize did not change; a configuration profile may manage it"* ]] || false
}

@test "a malformed line stops before anything is written" {
  printf 'com.apple.dock  autohide  boolean  true\n' >>"$conf"
  assert_fails macos_defaults_apply "$conf"
  [ -z "$(writes)" ]

  printf 'com.apple.dock  tilesize  float  big\n' >"$conf"
  run macos_defaults_apply "$conf"
  [ "$status" -ne 0 ]
  [[ "$output" == *":1: 'big' is not a valid float"* ]] || false
}

@test "doctor lists drift and changes nothing" {
  set_current com.apple.dock tilesize 48

  run macos_defaults_check "$conf"
  [ "$status" -eq 0 ]
  [[ "$output" == *"com.apple.dock tilesize is 48, expected 35"* ]] || false
  [[ "$output" == *"com.apple.finder ShowPathbar is not set, expected true"* ]] || false
  [[ "$output" == *"5 macOS setting(s) differ"* ]] || false
  [ -z "$(writes)" ]
}

@test "the tracked settings file is valid" {
  run macos_defaults_entries "$DOTFILES_DIR/macos/defaults.conf"
  [ "$status" -eq 0 ]
  [ "$(printf '%s\n' "$output" | wc -l | tr -d ' ')" -gt 10 ]
}
