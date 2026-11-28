#!/usr/bin/env bats
# Rex: the app is found by bundle ID, not by name.
# shellcheck disable=SC2329 # Rex functions call the command stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
}

teardown() {
  cleanup_dot_test
}

# make_test_app NAME BUNDLE_ID: an app bundle in the temporary ~/Applications.
make_test_app() {
  local plist="$HOME/Applications/$1.app/Contents/Info.plist"
  mkdir -p "$(dirname "$plist")"
  plutil -create xml1 "$plist"
  plutil -insert CFBundleIdentifier -string "$2" "$plist"
}

@test "rex_installed_apps finds a renamed Rex and ignores other apps" {
  make_test_app "Renamed Rex (test)" "$REX_BUNDLE_ID"
  make_test_app "Not Rex" com.example.other

  run rex_installed_apps
  [ "$status" -eq 0 ]
  [[ "$output" == *"$HOME/Applications/Renamed Rex (test).app"* ]]
  [[ "$output" != *"Not Rex"* ]]
}

@test "rex_app_running asks Launch Services by bundle ID" {
  lsappinfo() { :; }
  assert_fails rex_app_running

  lsappinfo() { printf 'ASN:0x0-0x1:\n'; }
  rex_app_running
}

# Use a local fixture in place of downloading and mounting a real disk image.
stub_rex_disk_image() {
  curl() { :; }
  hdiutil() {
    [[ "$1" == attach ]] || return 0
    while [[ "$#" -gt 1 ]]; do
      if [[ "$1" == -mountpoint ]]; then
        mkdir -p "$2" || return 1
        ditto "$HOME/Applications" "$2"
        return $?
      fi
      shift
    done
    return 1
  }
}

@test "rex_install_dmg installs a renamed bundle and verifies it before copying" {
  make_test_app "Renamed Rex (test)" "$REX_BUNDLE_ID"
  make_test_app "Rex Beta" com.example.other
  stub_rex_disk_image
  rex_verify_app() { [[ "$1" == */'Renamed Rex (test).app' ]]; }

  local destination="$HOME/Installed Rex.app"
  rex_install_dmg unused "$destination"
  [ "$(plutil -extract CFBundleIdentifier raw -o - "$destination/Contents/Info.plist")" = "$REX_BUNDLE_ID" ]
}

@test "rex_install_dmg rejects an image with no matching bundle" {
  make_test_app "Rex Beta" com.example.other
  stub_rex_disk_image

  run rex_install_dmg unused "$HOME/Installed Rex.app"
  [ "$status" -eq 1 ]
  [[ "$output" == *"has no app with bundle ID"* ]]
  [ ! -e "$HOME/Installed Rex.app" ]
}

@test "rex_install_dmg rejects an image with multiple matching bundles" {
  make_test_app "Rex One" "$REX_BUNDLE_ID"
  make_test_app "Rex Two" "$REX_BUNDLE_ID"
  stub_rex_disk_image

  run rex_install_dmg unused "$HOME/Installed Rex.app"
  [ "$status" -eq 1 ]
  [[ "$output" == *"has more than one app with bundle ID"* ]]
  [ ! -e "$HOME/Installed Rex.app" ]
}
