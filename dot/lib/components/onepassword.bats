#!/usr/bin/env bats
# 1Password app preferences: dot only reads settings.json and reports differences.
# The settings files are fixtures in the temporary HOME.
# shellcheck disable=SC2329 # the component calls the install stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
}

teardown() {
  cleanup_dot_test
}

# write_settings JSON: the app's settings file for the current test platform.
write_settings() {
  local settings
  settings="$(onepassword_settings_file)"
  mkdir -p "$(dirname "$settings")"
  printf '%s\n' "$1" >"$settings"
}

# The wanted preferences as settings.json would hold them, plus an unmanaged key.
matching_settings() {
  jq -c '(map({(.key): .value}) | add) + {"version": 1, "authTags": {"x": "tag"}, "app.defaultVaultForSaving": "vault"}' \
    <<<"$ONEPASSWORD_PREFERENCES"
}

@test "macOS settings live in 1Password's group container" {
  [ "$(onepassword_settings_file)" = "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/Library/Application Support/1Password/Data/settings/settings.json" ]
}

@test "Linux settings live in ~/.config/1Password" {
  use_platform_for_test arch
  [ "$(onepassword_settings_file)" = "$HOME/.config/1Password/settings/settings.json" ]
}

@test "matching preferences pass" {
  write_settings "$(matching_settings)"
  run component_onepassword_check
  [ "$status" -eq 0 ]
  output_has "1Password preferences match"
  output_lacks "expected"
}

@test "a different value is reported with where to change it" {
  write_settings "$(matching_settings | jq -c '."security.autolock.minutes" = 240')"
  run component_onepassword_check
  [ "$status" -eq 0 ]
  output_has 'security.autolock.minutes is 240, expected 60 (Settings > Security > Auto-lock)'
  output_has "onepassword://settings/security"
}

@test "a missing key uses its documented default, or is reported as not set" {
  write_settings "$(matching_settings | jq -c 'del(."sshAgent.sshSessionDuration", ."sshAgent.enabled", ."privacy.checkHibp")')"
  run component_onepassword_check
  [ "$status" -eq 0 ]
  output_lacks "sshSessionDuration"
  output_has 'sshAgent.enabled is false, expected true'
  output_has 'privacy.checkHibp is not set, expected true'
}

@test "the check never changes settings.json" {
  write_settings '{"security.autolock.minutes": 240, "authTags": {"security.autolock.minutes": "tag"}}'
  cp "$(onepassword_settings_file)" "$DOT_TEST_TMP/before"
  run component_onepassword_check
  [ "$status" -eq 0 ]
  cmp "$DOT_TEST_TMP/before" "$(onepassword_settings_file)"
}

@test "a missing or unreadable settings file warns without failing" {
  run component_onepassword_check
  [ "$status" -eq 0 ]
  output_has "1Password has no settings file yet"

  write_settings 'not json'
  run component_onepassword_check
  [ "$status" -eq 0 ]
  output_has "Cannot read 1Password preferences"
}

@test "macOS install only reports preferences" {
  onepassword_apt_install() { echo "apt install ran"; }
  onepassword_pacman_install() { echo "pacman install ran"; }
  write_settings "$(matching_settings)"
  run component_onepassword_install
  [ "$status" -eq 0 ]
  output_lacks "install ran"
  output_has "1Password preferences match"
}

@test "a failed Linux install stops before the preference report" {
  use_platform_for_test arch
  onepassword_pacman_install() { return 1; }
  write_settings "$(matching_settings)"
  run component_onepassword_install
  [ "$status" -eq 1 ]
  output_lacks "1Password preferences match"
}

@test "1Password pending asks for a sign-in until op lists an account" {
  op() { printf '%s' "$op_accounts"; }
  op_accounts=""
  probe_person_step onepassword
  [ "$PERSON_STEP_STATE" = pending ]

  op_accounts="my.1password.com"
  probe_person_step onepassword
  [ "$PERSON_STEP_STATE" = "done" ]

  op() { return 1; }
  probe_person_step onepassword
  [ "$PERSON_STEP_STATE" = unknown ]
}
