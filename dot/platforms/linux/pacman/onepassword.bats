#!/usr/bin/env bats
# 1Password on Arch Linux: pacman, makepkg, git, gpg, and curl are
# stubs that record every call, so nothing is downloaded, built, or installed.
# shellcheck disable=SC2329 # the onepassword functions call the command stubs

setup() {
  load "../../../tests/test-helpers"
  use_temporary_home
  export DOT_DISPLAY_MANAGER_UNIT="$DOT_TEST_TMP/display-manager.service"
  load_dot_for_test
  use_platform_for_test arch
  COMMAND_LOG="$DOT_TEST_TMP/commands"
  : >"$COMMAND_LOG"
  mkdir -p "$ONEPASSWORD_CLI_PKGBUILD_DIR"
  printf 'pkgname=1password-cli\npkgver=2.43.0\npkgrel=1\n' >"$ONEPASSWORD_CLI_PKGBUILD_DIR/PKGBUILD"

  # What the stubs report.
  installed_cli=""
  installed_app=""
  aur_maintainer=1Password
  aur_version=8.12.50-20
  key_in_keyring=true
  srcinfo_key="$ONEPASSWORD_SIGNING_KEY"
  srcinfo_source="https://downloads.1password.com/linux/tar/stable/x86_64/1password-8.12.50.x64.tar.gz"

  # Replaces dot's run_as_root, so it is defined after dot loads.
  ORIGINAL_RUN_AS_ROOT="$(declare -f run_as_root)"
  run_as_root() { log "root $*"; }
}

teardown() {
  cleanup_dot_test
}

log() { printf '%s\n' "$*" >>"$COMMAND_LOG"; }

# use_desktop: enable a display manager, as on a machine with a desktop.
use_desktop() { : >"$DOT_DISPLAY_MANAGER_UNIT"; }

pacman() {
  log "pacman $*"
  case "$*" in
    '-Q 1password-cli') [[ -n "$installed_cli" ]] && printf '1password-cli %s\n' "$installed_cli" ;;
    '-Q 1password') [[ -n "$installed_app" ]] && printf '1password %s\n' "$installed_app" ;;
    *) return 1 ;;
  esac
}

# vercmp A B: like pacman's, for the versions these tests use.
vercmp() {
  if [[ "$1" == "$2" ]]; then
    printf '0\n'
  elif [[ "$(printf '%s\n' "$1" "$2" | sort -V | head -n 1)" == "$1" ]]; then
    printf -- '-1\n'
  else
    printf '1\n'
  fi
}

curl() {
  log "curl ${*: -1}"
  printf '{"results":[{"Name":"1password","Maintainer":"%s","Version":"%s"}]}\n' "$aur_maintainer" "$aur_version"
}

gpg() {
  log "gpg $*"
  [[ "$1" == --list-keys && "$key_in_keyring" == true ]]
}

git() {
  log "git $*"
  local dir="${*: -1}"
  mkdir -p "$dir"
  printf 'pkgbase = 1password\n\tsource = %s\n\tvalidpgpkeys = %s\n' "$srcinfo_source" "$srcinfo_key" >"$dir/.SRCINFO"
}

makepkg() {
  log "makepkg $* (in ${PWD##*/})"
  if [[ "$*" == --packagelist ]]; then
    printf '%s/%s-1.0-1-x86_64.pkg.tar.zst\n' "$PKGDEST" "${PWD##*/}"
  else
    : >"$PKGDEST/${PWD##*/}-1.0-1-x86_64.pkg.tar.zst"
  fi
}

@test "a machine without a display manager gets only the CLI; a desktop also gets the app" {
  [ "$(onepassword_packages)" = 1password-cli ]

  use_desktop
  [ "$(onepassword_packages)" = $'1password-cli\n1password' ]
}

@test "the CLI's wanted version comes from dot's PKGBUILD, without the network" {
  [ "$(onepassword_wanted_version 1password-cli)" = 2.43.0-1 ]
  [ ! -s "$COMMAND_LOG" ]
}

@test "dot builds the app only while 1Password maintains the AUR package" {
  [ "$(onepassword_wanted_version 1password)" = 8.12.50-20 ]

  aur_maintainer=someone-else
  run onepassword_wanted_version 1password
  [ "$status" -eq 1 ]
  output_has "maintained by 'someone-else', not 1Password; not building it"
}

@test "the AUR checkout must accept only 1Password's key and download only from 1Password" {
  local dir="$DOT_TEST_TMP/aur"
  mkdir -p "$dir"
  printf '\tsource = %s\n\tvalidpgpkeys = %s\n' "$srcinfo_source" "$ONEPASSWORD_SIGNING_KEY" >"$dir/.SRCINFO"
  onepassword_check_srcinfo "$dir"

  printf '\tsource = %s\n\tvalidpgpkeys = %s\n\tvalidpgpkeys = 0123456789ABCDEF0123456789ABCDEF01234567\n' \
    "$srcinfo_source" "$ONEPASSWORD_SIGNING_KEY" >"$dir/.SRCINFO"
  run onepassword_check_srcinfo "$dir"
  [ "$status" -eq 1 ]
  output_has "does not accept only 1Password's signing key"

  printf '\tsource = %s\n\tsource = https://example.com/payload.sh\n\tvalidpgpkeys = %s\n' \
    "$srcinfo_source" "$ONEPASSWORD_SIGNING_KEY" >"$dir/.SRCINFO"
  run onepassword_check_srcinfo "$dir"
  [ "$status" -eq 1 ]
  output_has "downloads from outside downloads.1password.com"
}

@test "install builds nothing and needs no root when every package is current" {
  use_desktop
  installed_cli=2.43.0-1
  installed_app=8.12.50-20

  run component_onepassword_install
  [ "$status" -eq 0 ]
  output_has "1password-cli 2.43.0-1" "1password 8.12.50-20"
  [ "$(grep -c '^makepkg\|^git\|^root' "$COMMAND_LOG")" -eq 0 ]
}

@test "install builds missing packages as the user, then installs them with pacman -U as root" {
  use_desktop

  run component_onepassword_install
  [ "$status" -eq 0 ]
  grep -qx 'makepkg --nodeps --noconfirm --cleanbuild (in 1password-cli)' "$COMMAND_LOG"
  grep -qx "git clone --quiet --depth 1 $ONEPASSWORD_AUR_URL/1password.git $(grep -o '/[^ ]*/1password$' "$COMMAND_LOG" | head -n 1)" "$COMMAND_LOG"
  grep -qx 'makepkg --nodeps --noconfirm --cleanbuild (in 1password)' "$COMMAND_LOG"
  grep -qE '^root pacman -U --noconfirm /.*/1password-cli-1\.0-1-x86_64\.pkg\.tar\.zst /.*/1password-1\.0-1-x86_64\.pkg\.tar\.zst$' "$COMMAND_LOG"
  # The build directory is gone afterwards.
  [ -z "$(find "${TMPDIR:-/tmp}" -maxdepth 1 -name 'dot-1password.*' -newer "$COMMAND_LOG" 2>/dev/null)" ]
}

@test "install refuses an AUR checkout from outside 1Password before makepkg runs" {
  use_desktop
  installed_cli=2.43.0-1
  srcinfo_source=https://example.com/1password.tar.gz

  run component_onepassword_install
  [ "$status" -eq 1 ]
  output_has "downloads from outside downloads.1password.com"
  [ "$(grep -c '^makepkg\|^root' "$COMMAND_LOG")" -eq 0 ]
}

@test "install with --no-root builds, then fails at pacman -U without sudo" {
  # Keep dot's own run_as_root, which the setup replaced, with sudo stubbed.
  eval "$ORIGINAL_RUN_AS_ROOT"
  id() { [ "$1" = -u ] && printf '1000\n'; }
  sudo() { log "sudo $*"; }
  DOT_NO_ROOT=true

  run component_onepassword_install
  [ "$status" -eq 1 ]
  output_has "Running 'pacman -U --noconfirm" "--no-root forbids sudo"
  [ "$(grep -c '^sudo' "$COMMAND_LOG")" -eq 0 ]
}

@test "an unsupported Linux family cannot pass the 1Password check" {
  DOT_PACKAGE_MANAGER=""
  assert_fails component_onepassword_check
  assert_fails component_onepassword_install
  [ ! -s "$COMMAND_LOG" ]
}

@test "doctor fails when the installed CLI cannot run" {
  installed_cli=2.43.0-1
  op() { return 1; }
  assert_fails component_onepassword_check
}

@test "doctor names the missing packages" {
  op() { [ "$1" = --version ]; }
  installed_cli=2.43.0-1
  run component_onepassword_check
  [ "$status" -eq 0 ]
  [ "$output" = "✓ 1password-cli 2.43.0-1" ]

  use_desktop
  run component_onepassword_check
  [ "$status" -eq 1 ]
  output_has "1password is missing; run 'dot init --only onepassword'"
}
