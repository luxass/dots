#!/usr/bin/env bats
# Rex: the macOS app is found by bundle ID, not by name; Linux uses stubs for
# rex, curl, the installer, and systemctl.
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
  command -v plutil >/dev/null || skip "needs macOS plutil"
  mkdir -p "$(dirname "$plist")"
  plutil -create xml1 "$plist"
  plutil -insert CFBundleIdentifier -string "$2" "$plist"
}

@test "rex_installed_apps finds a renamed Rex and ignores other apps" {
  make_test_app "Renamed Rex (test)" "$REX_BUNDLE_ID"
  make_test_app "Not Rex" com.example.other

  run rex_installed_apps
  [ "$status" -eq 0 ]
  [[ "$output" == *"$HOME/Applications/Renamed Rex (test).app"* ]] || false
  [[ "$output" != *"Not Rex"* ]] || false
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
  [[ "$output" == *"has no app with bundle ID"* ]] || false
  [ ! -e "$HOME/Installed Rex.app" ]
}

@test "rex_install_dmg rejects an image with multiple matching bundles" {
  make_test_app "Rex One" "$REX_BUNDLE_ID"
  make_test_app "Rex Two" "$REX_BUNDLE_ID"
  stub_rex_disk_image

  run rex_install_dmg unused "$HOME/Installed Rex.app"
  [ "$status" -eq 1 ]
  [[ "$output" == *"has more than one app with bundle ID"* ]] || false
  [ ! -e "$HOME/Installed Rex.app" ]
}

# use_linux_rex_stubs: act as Ubuntu with apt. PATH holds only the stub
# directory and system tools, so no real rex, curl download, or systemd runs.
use_linux_rex_stubs() {
  DOT_OS=linux
  DOT_PACKAGE_MANAGER=apt
  REX_TEST_BIN="$DOT_TEST_TMP/bin"
  REX_TEST_LOG="$DOT_TEST_TMP/rex.log"
  export REX_TEST_LOG
  export TMPDIR="$DOT_TEST_TMP/tmp"
  mkdir -p "$REX_TEST_BIN" "$TMPDIR"
  : >"$REX_TEST_LOG"
  # The system tools without a rex, so a Rex installed on the test machine stays out of reach.
  # It lives in the bats file directory: teardown deletes DOT_TEST_TMP while PATH still names it.
  REX_TEST_SYSTEM_BIN="$BATS_FILE_TMPDIR/system-bin"
  mkdir -p "$REX_TEST_SYSTEM_BIN"
  # On merged /usr systems /bin repeats /usr/bin, so ln reports the duplicates; skip them.
  ln -s /usr/bin/* /bin/* "$REX_TEST_SYSTEM_BIN" 2>/dev/null || true
  rm -f "$REX_TEST_SYSTEM_BIN/rex"
  PATH="$REX_TEST_BIN:$REX_TEST_SYSTEM_BIN"
  unset REX_BIN_DIR XDG_RUNTIME_DIR
  dpkg-query() { return 1; }
  systemctl() { return 1; }
  curl() { printf 'curl\n' >>"$REX_TEST_LOG"; }
  confirm() {
    printf 'confirm %s\n' "$1" >>"$REX_TEST_LOG"
    return 0
  }
}

# make_rex_stub superlogical|perl [CONFIG_STATUS]: a rex on PATH that logs its
# arguments. `rex config check` exits with CONFIG_STATUS (default 0).
# Superlogical's prints "rex VERSION"; Ubuntu's Perl (R)?ex has no such command.
make_rex_stub() {
  local config_status="${2:-0}" version_line='echo "rex 0.1.0-alpha.2460"'
  if [[ "$1" == perl ]]; then
    version_line='echo "No Rexfile found."; exit 1'
  fi
  cat >"$REX_TEST_BIN/rex" <<EOF
#!/bin/sh
printf 'rex %s\n' "\$*" >>"\$REX_TEST_LOG"
case "\$*" in
  version) $version_line ;;
  'server install --help') printf 'Usage:\n  rex server install [flags]\n' ;;
  '--autostart=false config check') exit $config_status ;;
  '--autostart=false server status') exit 1 ;;
esac
EOF
  chmod +x "$REX_TEST_BIN/rex"
}

@test "rex_linux_cli accepts Superlogical's rex and rejects Ubuntu's Perl rex" {
  use_linux_rex_stubs
  assert_fails rex_linux_cli

  make_rex_stub perl
  assert_fails rex_linux_cli

  make_rex_stub superlogical
  run rex_linux_cli
  [ "$status" -eq 0 ]
  [ "$output" = "$REX_TEST_BIN/rex" ]
}

@test "rex_is_superlogical asks dpkg about /usr/bin/rex before running it" {
  use_linux_rex_stubs
  rex_version_line() { printf 'ran\n' >>"$REX_TEST_LOG"; }

  dpkg-query() { printf 'Debian Perl Group <pkg-perl-maintainers@lists.alioth.debian.org>'; }
  assert_fails rex_is_superlogical /usr/bin/rex
  [ ! -s "$REX_TEST_LOG" ]

  dpkg-query() { printf 'Superlogical <support@superlogical.com>'; }
  rex_is_superlogical /usr/bin/rex
  [ ! -s "$REX_TEST_LOG" ]
}

@test "rex_install_linux runs Superlogical's installer for the snapshot channel, then deletes it" {
  use_linux_rex_stubs
  make_rex_stub perl
  curl() {
    while [[ "$#" -gt 0 ]]; do
      if [[ "$1" == -o ]]; then
        printf '#!/bin/sh\n' >"$2"
        return 0
      fi
      shift
    done
    return 1
  }
  sh() {
    [[ -f "$1" ]] || return 1
    printf 'installer %s\n' "${*:2}" >>"$REX_TEST_LOG"
    make_rex_stub superlogical
  }

  run rex_install_linux
  [ "$status" -eq 0 ]
  [[ "$output" == *"not Superlogical's Rex"* ]] || false
  [[ "$output" == *"Installed Rex (rex 0.1.0-alpha.2460)"* ]] || false
  grep -qxF "confirm Install Rex (snapshot channel) from Superlogical's apt repository?" "$REX_TEST_LOG"
  grep -qxF "installer --channel snapshot" "$REX_TEST_LOG"
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "rex_install_linux on Arch runs the same installer and says pacman keeps Rex up to date" {
  use_linux_rex_stubs
  DOT_PACKAGE_MANAGER=pacman
  curl() {
    while [[ "$#" -gt 0 ]]; do
      if [[ "$1" == -o ]]; then
        printf '#!/bin/sh\n' >"$2"
        return 0
      fi
      shift
    done
    return 1
  }
  sh() {
    [[ -f "$1" ]] || return 1
    printf 'installer %s\n' "${*:2}" >>"$REX_TEST_LOG"
    make_rex_stub superlogical
  }

  run rex_install_linux
  [ "$status" -eq 0 ]
  output_has "also upgrades the rest of the system (pacman -Syu)" "Installed Rex (rex 0.1.0-alpha.2460); pacman keeps it up to date"
  output_lacks "apt"
  grep -qxF "confirm Install Rex (snapshot channel) from Superlogical's pacman repository?" "$REX_TEST_LOG"
  grep -qxF "installer --channel snapshot" "$REX_TEST_LOG"
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "rex_install_linux keeps an installed Rex and never downloads" {
  use_linux_rex_stubs
  make_rex_stub superlogical

  run rex_install_linux
  [ "$status" -eq 0 ]
  [[ "$output" == *"Rex is installed (rex 0.1.0-alpha.2460)"* ]] || false
  assert_fails grep -q '^curl\|^confirm' "$REX_TEST_LOG"
}

@test "rex_install_linux downloads nothing when declined or without apt or pacman" {
  use_linux_rex_stubs
  confirm() { return 1; }
  run rex_install_linux
  [ "$status" -eq 0 ]
  [[ "$output" == *"Skipping Rex"* ]] || false

  DOT_PACKAGE_MANAGER=""
  confirm() { printf 'confirm\n' >>"$REX_TEST_LOG"; }
  run rex_install_linux
  [ "$status" -eq 0 ]
  [[ "$output" == *"only through apt or pacman"* ]] || false
  [ ! -s "$REX_TEST_LOG" ]
}

@test "rex_install_linux with --no-root fails before the installer, which runs sudo itself" {
  use_linux_rex_stubs
  DOT_NO_ROOT=true
  id() { [ "$1" = -u ] && printf '1000\n'; }
  curl() { printf 'curl\n' >>"$REX_TEST_LOG"; }

  run rex_install_linux
  [ "$status" -eq 1 ]
  output_has "Installing Rex needs root, and --no-root forbids sudo"
  [ ! -s "$REX_TEST_LOG" ]
}

@test "rex_install_linux refuses a download that is not a shell script" {
  use_linux_rex_stubs
  curl() {
    printf '<html>\n' >"${*: -2:1}"
  }
  sh() { printf 'installer\n' >>"$REX_TEST_LOG"; }

  run rex_install_linux
  [ "$status" -eq 1 ]
  [[ "$output" == *"not a shell script"* ]] || false
  assert_fails grep -qx installer "$REX_TEST_LOG"
  [ -z "$(ls -A "$TMPDIR")" ]
}

@test "rex_configure_linux checks the configuration and skips macOS app steps" {
  use_linux_rex_stubs
  make_rex_stub superlogical
  defaults() { printf 'macos\n' >>"$REX_TEST_LOG"; }
  plutil() { printf 'macos\n' >>"$REX_TEST_LOG"; }
  lsappinfo() { printf 'macos\n' >>"$REX_TEST_LOG"; }
  rex_setup_terminfo() { printf 'terminfo %s\n' "$1" >>"$REX_TEST_LOG"; }
  rex_setup_agents() { printf 'agents %s\n' "$1" >>"$REX_TEST_LOG"; }

  run rex_configure_linux
  [ "$status" -eq 0 ]
  grep -qxF "rex --autostart=false config check" "$REX_TEST_LOG"
  grep -qxF "terminfo $REX_TEST_BIN/rex" "$REX_TEST_LOG"
  grep -qxF "agents $REX_TEST_BIN/rex" "$REX_TEST_LOG"
  assert_fails grep -qx 'macos\|rex --autostart=false config reload' "$REX_TEST_LOG"

  make_rex_stub superlogical 1
  run rex_configure_linux
  [ "$status" -eq 1 ]
  [[ "$output" == *"Rex configuration is invalid"* ]] || false
}

@test "rex_setup_linux_server offers rex server install only when it is missing" {
  use_linux_rex_stubs
  make_rex_stub superlogical
  run rex_setup_linux_server "$REX_TEST_BIN/rex"
  [ "$status" -eq 0 ]
  [[ "$output" == *"rex server start"* ]] || false
  assert_fails grep -q '^confirm' "$REX_TEST_LOG"

  systemctl() { [[ "$*" == "--user show-environment" ]]; }
  run rex_setup_linux_server "$REX_TEST_BIN/rex"
  [ "$status" -eq 0 ]
  grep -qxF "confirm Install Rex's systemd user server (rex server install)?" "$REX_TEST_LOG"
  grep -qxF "rex server install" "$REX_TEST_LOG"

  : >"$REX_TEST_LOG"
  systemctl() { [[ "$*" == "--user show-environment" || "$*" == "--user is-enabled --quiet rex.socket" ]]; }
  run rex_setup_linux_server "$REX_TEST_BIN/rex"
  [ "$status" -eq 0 ]
  [[ "$output" == *"user server is installed"* ]] || false
  [ ! -s "$REX_TEST_LOG" ]
}

@test "rex_check_linux warns without Rex and fails on invalid configuration" {
  use_linux_rex_stubs
  rex_check_optional_setup() { printf 'optional\n' >>"$REX_TEST_LOG"; }

  run component_rex_check
  [ "$status" -eq 0 ]
  [[ "$output" == *"Rex is not installed"* ]] || false

  make_rex_stub perl
  run component_rex_check
  [ "$status" -eq 0 ]
  [[ "$output" == *"not Superlogical's Rex"* ]] || false

  make_rex_stub superlogical
  run component_rex_check
  [ "$status" -eq 0 ]
  [[ "$output" == *"Rex CLI and configuration (rex 0.1.0-alpha.2460)"* ]] || false
  grep -qx optional "$REX_TEST_LOG"

  make_rex_stub superlogical 1
  run component_rex_check
  [ "$status" -eq 1 ]
}
