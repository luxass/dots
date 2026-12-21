#!/usr/bin/env bats
# Cua Driver: cua-driver is a stub script that records every call, curl is a stub that writes
# a fake installer, and codesign is a stub. PATH holds only the temporary ~/.local/bin, the
# stub directory, and system tools, so the real cua-driver never runs and nothing is downloaded.
# shellcheck disable=SC2329 # the Cua functions call the command stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  unset SSH_CONNECTION SSH_CLIENT SSH_TTY

  COMMAND_LOG="$DOT_TEST_TMP/commands"
  cua_stub="$DOT_TEST_TMP/cua-driver-stub"
  daemon_running_file="$DOT_TEST_TMP/daemon-running"
  updater_environment="$DOT_TEST_TMP/updater-environment"
  # The installer is downloaded below TMPDIR. A private one shows what an install leaves behind.
  TMPDIR="$DOT_TEST_TMP/tmp"
  PATH_BEFORE_TEST="$PATH"
  export COMMAND_LOG cua_stub daemon_running_file updater_environment TMPDIR PATH_BEFORE_TEST
  mkdir -p "$TMPDIR" "$DOT_TEST_TMP/bin" "$HOME/.local/bin"
  : >"$COMMAND_LOG"

  # What the stubs report: an update is available, the daemon is stopped (start_stub_daemon
  # starts it), both permissions are granted, and the app's signature is valid.
  export update_response='{"update_available":true}'
  export permissions_response='{"accessibility":true,"screen_recording":true}'
  export failing_cua_call="" daemon_survives_stop=false installer_result=works
  download_result=works
  app_signature=valid

  # The stub cua-driver: log the call, fail the one named in failing_cua_call, and answer
  # from the variables above. `stop` stops the daemon unless daemon_survives_stop is true.
  # `update --apply` records whether it was told to leave shell startup files alone.
  cat >"$cua_stub" <<'STUB'
#!/bin/bash
printf 'cua-driver %s\n' "$*" >>"$COMMAND_LOG"
[[ "$*" != "$failing_cua_call" ]] || exit 1
case "$*" in
  --version) echo "cua-driver 1.0.0" ;;
  'check-update --json') printf '%s\n' "$update_response" ;;
  status) [[ -e "$daemon_running_file" ]] ;;
  stop) [[ "$daemon_survives_stop" == true ]] || rm -f "$daemon_running_file" ;;
  'update --apply') printf '%s\n' "${CUA_DRIVER_RS_NO_MODIFY_PATH:-unset}" >"$updater_environment" ;;
  'permissions status --json') printf '%s\n' "$permissions_response" ;;
esac
STUB
  # jq stays real: this wrapper finds it on the PATH the test started with.
  cat >"$DOT_TEST_TMP/bin/jq" <<'STUB'
#!/bin/bash
PATH="$PATH_BEFORE_TEST"
exec jq "$@"
STUB
  chmod +x "$cua_stub" "$DOT_TEST_TMP/bin/jq"
  PATH="$HOME/.local/bin:$DOT_TEST_TMP/bin:/usr/bin:/bin"
}

teardown() {
  cleanup_dot_test
}

# install_stub_cua_driver: put the stub CLI in the temporary ~/.local/bin, where the real
# installer puts the real one. Without this call the machine has no cua-driver.
install_stub_cua_driver() {
  cp "$cua_stub" "$HOME/.local/bin/cua-driver"
}

# start_stub_daemon: `cua-driver status` succeeds until `cua-driver stop` stops the daemon.
start_stub_daemon() {
  touch "$daemon_running_file"
}

# curl: log the call and write the fake installer to the -o file. The fake installer logs its
# arguments and puts the stub CLI in the --bin-dir directory. With installer_result=fails it
# then fails, as a real installer can with the CLI already in place. With installs-nothing it
# succeeds and installs nothing.
curl() {
  local installer_file=""

  printf 'curl %s\n' "$*" >>"$COMMAND_LOG"
  [[ "$download_result" == works ]] || return 22
  while [[ "$#" -gt 0 ]]; do
    if [[ "$1" == -o ]]; then
      installer_file="$2"
      shift
    fi
    shift
  done
  [[ -n "$installer_file" ]] || return 1
  cat >"$installer_file" <<'INSTALLER'
printf 'installer %s\n' "$*" >>"$COMMAND_LOG"
[[ "$installer_result" != installs-nothing ]] || exit 0
[[ "$1" == --bin-dir ]] || exit 1
mkdir -p "$2"
cp "$cua_stub" "$2/cua-driver"
[[ "$installer_result" != fails ]]
INSTALLER
}

# codesign: Linux has none, and on a Mac the real one must not decide a test.
codesign() {
  printf 'codesign %s\n' "$*" >>"$COMMAND_LOG"
  [[ "$app_signature" == valid ]]
}

# cua_changes: the calls that change the machine: a daemon stop, an update, the permission
# setup, a download, and an installer run.
cua_changes() {
  grep -E '^(cua-driver (stop|update --apply|permissions grant)|curl |installer )' "$COMMAND_LOG" || true
}

# create_cua_app: the app directory. The test helpers point CUA_DRIVER_APP at a temporary
# path (DOT_CUA_DRIVER_APP), so no test sees the real /Applications/CuaDriver.app, and the
# app is missing until a test calls this.
create_cua_app() {
  mkdir -p "$CUA_DRIVER_APP"
}

# agree_only_to TEXT: confirm answers yes to the question that contains TEXT and no to every
# other question. --yes would agree to all of them.
agree_only_to() {
  agreed_question="$1"
  confirm() {
    printf '%s\n' "$1"
    [[ "$1" == *"$agreed_question"* ]]
  }
}

@test "Ubuntu installs only the driver and leaves graphical access to the user" {
  use_platform_for_test ubuntu
  DOT_YES=true run component_cua_install
  [ "$status" -eq 0 ]
  grep -q -- '--no-connect --no-test' "$COMMAND_LOG"
  assert_fails grep -q 'permissions grant' "$COMMAND_LOG"
  WAYLAND_DISPLAY=wayland-0 run component_cua_check
  [ "$status" -eq 0 ]
  output_has "Wayland" "stopped"
  assert_fails grep -q 'permissions status' "$COMMAND_LOG"
}

@test "Arch doctor checks a running daemon without a macOS app" {
  use_platform_for_test arch
  assert_fails component_cua_check
  install_stub_cua_driver
  start_stub_daemon
  DISPLAY=:0 run component_cua_check
  [ "$status" -eq 0 ]
  output_has "daemon is running"
  [ -z "$(cua_changes)" ]
}

@test "SSH never opens permission dialogs even with automatic confirmation" {
  install_stub_cua_driver
  SSH_CONNECTION=remote DOT_YES=true run component_cua_install
  [ "$status" -eq 0 ]
  output_has "local graphical session"
  [ -z "$(cua_changes)" ]
}

@test "cua opens the permission setup only after a yes" {
  install_stub_cua_driver

  # Without a terminal the answer is no.
  run cua_offer_permissions
  [ "$status" -eq 0 ]
  output_has "macOS permissions require your approval: cua-driver permissions grant"
  [ ! -s "$COMMAND_LOG" ]

  DOT_YES=true run cua_offer_permissions
  [ "$status" -eq 0 ]
  [ "$(cat "$COMMAND_LOG")" = 'cua-driver permissions grant' ]
}

@test "cua reports a permission setup that did not complete" {
  install_stub_cua_driver
  failing_cua_call='permissions grant'

  DOT_YES=true run cua_offer_permissions
  [ "$status" -eq 1 ]
  output_has "Cua Driver permission setup did not complete; run 'cua-driver permissions grant' yourself"
}

@test "cua install leaves an existing install alone and downloads nothing" {
  install_stub_cua_driver

  run component_cua_install
  [ "$status" -eq 0 ]
  output_has "Cua Driver is already installed"
  # No download, no installer, no permission setup, and no other cua-driver call.
  [ ! -s "$COMMAND_LOG" ]
}

@test "cua install downloads the installer to a file and runs it for ~/.local/bin on the stable channel" {
  # The app is missing, so the install ends as incomplete. This test looks at the
  # download, the installer call, and what is left behind.
  run component_cua_install
  [ "$status" -eq 1 ]
  [ "$(grep '^installer ' "$COMMAND_LOG")" = "installer --bin-dir $HOME/.local/bin --no-modify-path --channel stable --no-connect --no-test" ]
  [ -x "$HOME/.local/bin/cua-driver" ]
  [ -z "$(ls -A "$TMPDIR")" ]

  # The installer came from the install URL and went to a file below TMPDIR.
  run grep '^curl ' "$COMMAND_LOG"
  output_has " $CUA_DRIVER_INSTALL_URL -o $TMPDIR/dot-cua." "/install.sh"
}

@test "cua install succeeds once the CLI and the app are in place, and only offers the permission setup" {
  create_cua_app

  run component_cua_install
  [ "$status" -eq 0 ]
  output_has "✓ Cua Driver installed"
  output_has "Open Cua Driver's macOS permission setup now?"
  assert_fails grep -q 'permissions grant' "$COMMAND_LOG"
}

@test "cua install fails when the app is missing after the installer ran" {
  run component_cua_install
  [ "$status" -eq 1 ]
  output_has "Cua Driver installation is incomplete; expected the CLI and $CUA_DRIVER_APP"
  output_lacks "macOS permission"
}

@test "cua install fails when the CLI is missing after the installer ran" {
  installer_result=installs-nothing

  run component_cua_install
  [ "$status" -eq 1 ]
  output_has "Cua Driver installation is incomplete; expected the CLI and $CUA_DRIVER_APP"
  output_lacks "macOS permission"
}

@test "cua install fails when the download fails and leaves no temporary directory" {
  download_result=fails

  run component_cua_install
  [ "$status" -eq 1 ]
  output_has "Failed to download the Cua Driver installer"
  # The failed download ends the install: no installer runs and no second problem is reported.
  output_lacks "Cua Driver installation is incomplete"
  assert_fails grep -q '^installer ' "$COMMAND_LOG"
  [ ! -e "$HOME/.local/bin/cua-driver" ]
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "cua install fails when the installer fails and leaves no temporary directory" {
  installer_result=fails

  run component_cua_install
  [ "$status" -eq 1 ]
  output_has "Failed to install Cua Driver"
  # The CLI that the failed installer left behind does not make the install a success.
  output_lacks "Cua Driver installed"
  output_lacks "Cua Driver installation is incomplete"
  output_lacks "macOS permission"
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "cua update warns and downloads nothing when the CLI is missing" {
  DOT_YES=true run component_cua_update
  [ "$status" -eq 0 ]
  output_has "Cua Driver is missing; run 'dot init'"
  [ ! -s "$COMMAND_LOG" ]
}

@test "cua update does nothing when no update is available" {
  install_stub_cua_driver
  start_stub_daemon
  update_response='{"update_available":false}'

  DOT_YES=true run component_cua_update
  [ "$status" -eq 0 ]
  output_has "✓ Cua Driver is current"
  [ -z "$(cua_changes)" ]
  [ -e "$daemon_running_file" ]
}

@test "cua update leaves a running daemon alone unless the user agrees" {
  install_stub_cua_driver
  start_stub_daemon

  # Without a terminal the answer is no.
  run component_cua_update
  [ "$status" -eq 0 ]
  output_has "Updating Cua Driver stops its daemon and interrupts connected computer-use sessions"
  output_has "Stop the Cua Driver daemon and update?"
  [ -z "$(cua_changes)" ]
  [ -e "$daemon_running_file" ]
}

@test "cua update stops a running daemon and then updates after a yes" {
  install_stub_cua_driver
  start_stub_daemon

  DOT_YES=true run component_cua_update
  [ "$status" -eq 0 ]
  output_has "interrupts connected computer-use sessions" "✓ Cua Driver updated"
  output_has "Reconnect Pi's computer server after updating"
  # --yes also agrees to the permission setup that follows an update.
  [ "$(cua_changes)" = $'cua-driver stop\ncua-driver update --apply\ncua-driver permissions grant' ]
  [ ! -e "$daemon_running_file" ]
}

@test "cua update aborts without updating when the daemon is still running after the stop" {
  install_stub_cua_driver
  start_stub_daemon
  daemon_survives_stop=true

  DOT_YES=true run component_cua_update
  [ "$status" -eq 1 ]
  output_has "Cua Driver daemon is still running or restarted; close computer-use sessions before retrying"
  [ "$(cua_changes)" = 'cua-driver stop' ]
}

@test "cua update aborts without updating when the stop command fails" {
  install_stub_cua_driver
  start_stub_daemon
  failing_cua_call=stop

  DOT_YES=true run component_cua_update
  [ "$status" -eq 1 ]
  output_has "Could not stop the Cua Driver daemon; update canceled"
  [ "$(cua_changes)" = 'cua-driver stop' ]
}

@test "cua update with a stopped daemon asks once and updates only after a yes" {
  install_stub_cua_driver

  # Without a terminal the answer is no.
  run component_cua_update
  [ "$status" -eq 0 ]
  output_has "Update Cua Driver using its native installer?"
  [ "$(grep -c '\[y/N\]' <<<"$output")" = 1 ]
  [ -z "$(cua_changes)" ]

  DOT_YES=true run component_cua_update
  [ "$status" -eq 0 ]
  output_has "✓ Cua Driver updated"
  # One question for the update, with no daemon to stop, and one for the permission setup.
  output_lacks "Stop the Cua Driver daemon"
  [ "$(grep -c '\[y/N\]' <<<"$output")" = 2 ]
  [ "$(cua_changes)" = $'cua-driver update --apply\ncua-driver permissions grant' ]
  # The native updater is told not to edit shell startup files.
  [ "$(cat "$updater_environment")" = 1 ]
}

@test "cua update does not take a yes to the update as a yes to the permission setup" {
  install_stub_cua_driver
  agree_only_to "Update Cua Driver"

  run component_cua_update
  [ "$status" -eq 0 ]
  output_has "Open Cua Driver's macOS permission setup now?"
  [ "$(cua_changes)" = 'cua-driver update --apply' ]
}

@test "cua update treats an invalid check-update response as an error" {
  install_stub_cua_driver
  start_stub_daemon

  for update_response in '' 'not json' '{}' '{"update_available":"true"}'; do
    DOT_YES=true run component_cua_update
    [ "$status" -eq 1 ]
    output_has "Invalid Cua Driver update response"
  done
  [ -z "$(cua_changes)" ]
  [ -e "$daemon_running_file" ]
}

@test "cua update reports a failed update check as an error and changes nothing" {
  install_stub_cua_driver
  start_stub_daemon
  failing_cua_call='check-update --json'

  DOT_YES=true run component_cua_update
  [ "$status" -eq 1 ]
  output_has "Could not check for a Cua Driver update"
  [ -z "$(cua_changes)" ]
  [ -e "$daemon_running_file" ]
}

@test "cua update reports a failed update and does not open the permission setup" {
  install_stub_cua_driver
  failing_cua_call='update --apply'

  DOT_YES=true run component_cua_update
  [ "$status" -eq 1 ]
  output_has "Cua Driver update failed; inspect 'cua-driver --version' before retrying"
  output_lacks "Cua Driver updated"
  [ "$(cua_changes)" = 'cua-driver update --apply' ]
}

@test "cua check fails when the CLI is missing" {
  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "Cua Driver is missing; run 'dot init'"
  [ ! -s "$COMMAND_LOG" ]
}

@test "cua check reports a missing app as a failure" {
  install_stub_cua_driver

  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "Cua Driver signed app is missing: $CUA_DRIVER_APP"
}

@test "cua check reports an invalid app signature as a failure" {
  create_cua_app
  install_stub_cua_driver
  app_signature=invalid

  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "Cua Driver app signature is invalid"
  [ "$(grep '^codesign ' "$COMMAND_LOG")" = "codesign --verify --deep --strict $CUA_DRIVER_APP" ]
}

@test "cua check with a stopped daemon warns that permissions are unknown and does not query them" {
  install_stub_cua_driver

  # The app is missing here, so the check fails. The last test covers the passing case.
  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "Cua Driver daemon is stopped or unreachable"
  output_has "macOS permissions are unknown while the daemon is unavailable"
  # The permissions query can start a daemon, so a stopped daemon is never asked.
  assert_fails grep -q '^cua-driver permissions' "$COMMAND_LOG"
  [ -z "$(cua_changes)" ]
}

@test "cua check reports each missing permission as a failure" {
  install_stub_cua_driver
  start_stub_daemon

  permissions_response='{"accessibility":true,"screen_recording":false}'
  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "✓ Cua Driver Accessibility permission"
  output_has "✗ Cua Driver Screen Recording permission is missing or unknown; run 'cua-driver permissions grant' yourself"

  # A permission the response does not name is unknown, which is a failure too.
  permissions_response='{"screen_recording":true}'
  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "✗ Cua Driver Accessibility permission is missing or unknown"
  output_has "✓ Cua Driver Screen Recording permission"

  permissions_response='{"accessibility":false,"screen_recording":false}'
  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "✗ Cua Driver Accessibility permission is missing" "✗ Cua Driver Screen Recording permission is missing"
  # The check names the fix; it never opens the permission setup.
  [ -z "$(cua_changes)" ]
}

@test "cua check reports unreadable permissions as an error" {
  install_stub_cua_driver
  start_stub_daemon
  failing_cua_call='permissions status --json'

  run component_cua_check
  [ "$status" -eq 1 ]
  output_has "Could not read Cua Driver permissions"
}

@test "cua check passes for a signed app, with a stopped daemon or with both permissions granted" {
  create_cua_app
  install_stub_cua_driver

  # A stopped daemon is a warning, not a failure.
  run component_cua_check
  [ "$status" -eq 0 ]
  output_has "✓ Cua Driver signed app"

  start_stub_daemon
  run component_cua_check
  [ "$status" -eq 0 ]
  output_has "✓ Cua Driver signed app" "✓ Cua Driver daemon is running"
  output_has "✓ Cua Driver Accessibility permission" "✓ Cua Driver Screen Recording permission"
  [ -z "$(cua_changes)" ]
  [ -e "$daemon_running_file" ]
}
