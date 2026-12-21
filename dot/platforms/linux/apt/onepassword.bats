#!/usr/bin/env bats
# shellcheck disable=SC2329 # command stubs called by the component

setup() {
  load "../../../tests/test-helpers"
  load_dot_for_test
  use_platform_for_test ubuntu
  fixture="$DOT_TEST_TMP/system"
  sources="$fixture/etc/apt/sources.list.d"
  binary="$fixture/usr/bin/op"
  log="$DOT_TEST_TMP/calls"
  mkdir -p "$sources" "${binary%/*}"
  export PATH="${binary%/*}:$PATH"
  onepassword_apt_root() { printf '%s' "$fixture"; }
  dpkg() { echo amd64; }
  dpkg-query() { [ -f "$fixture/$3" ] && echo installed; }
  command_exists() {
    if [ "$1" = op ]; then
      [ -x "$binary" ]
    else
      command -v "$1" >/dev/null
    fi
  }
  run_as_root() {
    printf '%s\n' "$*" >>"$log"
    [[ "$*" == *"$fixture/"* ]] || return 1
    "$@"
  }
  gpg() { printf 'pub:\nfpr:::::::::%s:\n' "$ONEPASSWORD_SIGNING_KEY"; }
  curl() { return 1; }
  apt_get() {
    printf 'apt %s\n' "$*" >>"$log"
    [ "$1" != "${fail_phase:-}" ] || return 1
    local arg
    case "$1" in
      download)
        for arg in "$@"; do
          case "$arg" in
            1password | 1password-cli) touch "$arg.deb" ;;
          esac
        done
        ;;
      install)
        for arg in "$@"; do
          case "$arg" in
            */1password-cli.deb) install_fixture_cli ;;
            */1password.deb) touch "$fixture/1password" ;;
          esac
        done
        ;;
    esac
  }
}

teardown() {
  cleanup_dot_test
}

install_fixture_cli() {
  touch "$fixture/1password-cli"
  # shellcheck disable=SC2016 # the fixture reads its own argument
  printf '#!/bin/sh\n[ "$1" = --version ] || exit 1\necho 2.44.0\n' >"$binary"
  chmod +x "$binary"
}

stub_signing_material() {
  onepassword_apt_prepare() {
    printf 'key\n' >"$1/key.gpg"
    printf 'policy\n' >"$1/1password.pol"
  }
}

@test "Ubuntu installs both vendor packages, scopes downloads, then needs neither root nor downloads" {
  stub_signing_material
  component_onepassword_install
  grep -q '^apt update .*APT::Update::Error-Mode=any' "$log"
  grep -q '^apt download .*sourceparts=- .* 1password-cli 1password$' "$log"
  grep -q '^apt install -y --no-remove /.*\.deb' "$log"
  assert_fails grep -q '^apt install .*sourceparts' "$log"
  [ "$(<"$sources/1password.list")" = "$(onepassword_apt_source_line amd64)" ]
  [ -f "$fixture/etc/debsig/policies/AC2D62742012EA22/1password.pol" ]
  [ -f "$fixture/usr/share/debsig/keyrings/AC2D62742012EA22/debsig.gpg" ]
  : >"$log"
  DOT_NO_ROOT=true
  onepassword_apt_prepare() { return 1; }
  component_onepassword_install
  component_onepassword_check
  [ ! -s "$log" ]
}

@test "Ubuntu adds the app to a CLI-only machine without replacing op" {
  stub_signing_material
  install_fixture_cli
  assert_fails component_onepassword_check
  component_onepassword_install
  grep -q '^apt download .* 1password$' "$log"
  assert_fails grep -q '^apt download .*1password-cli' "$log"
  [ -f "$fixture/1password" ]
}

@test "strict Ubuntu doctor fails offline for missing, broken or shadowed op" {
  assert_fails cmd_doctor --strict --only onepassword
  touch "$fixture/1password"
  install_fixture_cli
  printf '#!/bin/sh\nexit 1\n' >"$binary"
  assert_fails component_onepassword_check
  install_fixture_cli
  run component_onepassword_check
  [ "$status" -eq 0 ]
  output_has 'source or signing key is missing'
  op() { return 0; }
  assert_fails component_onepassword_check
  [ ! -e "$log" ]
}

@test "unprepared no-root Ubuntu never attempts sudo or publishes a key" {
  DOT_NO_ROOT=true
  id() { echo 1000; }
  run component_onepassword_install
  [ "$status" -eq 1 ]
  output_has '--no-root forbids sudo'
  [ ! -e "$log" ]
}

@test "Ubuntu rejects an unexpected signing key before any system changes" {
  curl() { return 0; }
  gpg() { printf 'pub:\nfpr:::::::::WRONG:\n'; }
  run component_onepassword_install
  [ "$status" -eq 1 ]
  output_has 'Unexpected 1Password signing key'
  [ ! -e "$log" ]
}

@test "Ubuntu preserves conflicting sources and unmanaged binaries" {
  stub_signing_material
  echo local >"$sources/1password.list"
  assert_fails component_onepassword_install
  [ "$(<"$sources/1password.list")" = local ]
  echo custom >"$binary"
  assert_fails component_onepassword_install
  [ "$(<"$binary")" = custom ]
  [ ! -e "$log" ]
}

@test "a failed key publication leaves no source or partial key" {
  stub_signing_material
  install() { return 1; }
  assert_fails component_onepassword_install
  [ ! -e "$sources/1password.list" ]
  [ -z "$(find "$fixture" -type f)" ]
}

@test "Ubuntu reuses a matching source and retries a failed refresh or install" {
  stub_signing_material
  onepassword_apt_source_line amd64 >"$sources/vendor.list"
  fail_phase=update
  assert_fails component_onepassword_install
  assert_fails grep -q '^apt install' "$log"
  fail_phase=install
  assert_fails component_onepassword_install
  [ ! -e "$binary" ]
  fail_phase=''
  component_onepassword_install
  [ ! -e "$sources/1password.list" ]
  [ "$(<"$sources/vendor.list")" = "$(onepassword_apt_source_line amd64)" ]
}
