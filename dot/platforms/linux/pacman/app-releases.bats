#!/usr/bin/env bats
# shellcheck disable=SC2329 # the component calls the test stubs

setup() {
  load "../../../tests/test-helpers"
  load_dot_for_test
  use_platform_for_test arch
  archive="$DOT_TEST_TMP/tool.tar.gz"
  mkdir -p "$DOT_TEST_TMP/archive/bin"
  printf '#!/bin/sh\nexit 0\n' >"$DOT_TEST_TMP/archive/bin/fixture-tool"
  chmod +x "$DOT_TEST_TMP/archive/bin/fixture-tool"
  tar -czf "$archive" -C "$DOT_TEST_TMP/archive" bin
  digest="$(sha256_digest "$archive")"
  digest="${digest%% *}"
  curl() { cp "$archive" "${@: -2:1}"; }
}

teardown() { cleanup_dot_test; }

install_fixture_release() {
  arch_apps_release install fixture-tool "$1" https://publisher.example/tool.tar.gz "$2" tar.gz bin/fixture-tool
}

@test "an Arch release is verified before it is linked and installing it twice does not download twice" {
  run install_fixture_release 1.0 "$digest"
  [ "$status" -eq 0 ]
  [ -x "$ARCH_APPS_BIN_DIR/fixture-tool" ]
  [ "$(readlink "$ARCH_APPS_BIN_DIR/fixture-tool")" = "$ARCH_APPS_RELEASE_DIR/fixture-tool/1.0/bin/fixture-tool" ]

  curl() { return 1; }
  run install_fixture_release 1.0 "$digest"
  [ "$status" -eq 0 ]
}

@test "a bad digest does not replace the previous release or leave a staged install" {
  install_fixture_release 1.0 "$digest"
  run install_fixture_release 2.0 wrong-digest
  [ "$status" -eq 1 ]
  output_has "did not match its SHA-256"
  [ "$(readlink "$ARCH_APPS_BIN_DIR/fixture-tool")" = "$ARCH_APPS_RELEASE_DIR/fixture-tool/1.0/bin/fixture-tool" ]
  [ ! -e "$ARCH_APPS_RELEASE_DIR/fixture-tool/2.0" ]
  [ -z "$(find "$ARCH_APPS_RELEASE_DIR" -name '.download.*' -print)" ]
}

@test "an archive without the expected executable is not linked" {
  run arch_apps_release install fixture-tool 1.0 https://publisher.example/tool.tar.gz "$digest" tar.gz bin/other-tool
  [ "$status" -eq 1 ]
  output_has "did not contain bin/other-tool"
  [ ! -e "$ARCH_APPS_BIN_DIR/fixture-tool" ]
}

@test "an existing unmanaged local installation is left alone" {
  mkdir -p "$ARCH_APPS_BIN_DIR"
  printf '%s\n' 'existing install' >"$ARCH_APPS_BIN_DIR/fixture-tool"
  curl() { return 1; }
  run install_fixture_release 1.0 "$digest"
  [ "$status" -eq 0 ]
  output_has "Leaving the existing fixture-tool installation alone"
  [ ! -L "$ARCH_APPS_BIN_DIR/fixture-tool" ]
  [ "$(<"$ARCH_APPS_BIN_DIR/fixture-tool")" = 'existing install' ]
}

@test "a verified AppImage is extracted once and runs without its updater environment" {
  cat >"$archive" <<'APPIMAGE'
#!/bin/sh
[ "$1" = --appimage-extract ] || exit 1
mkdir squashfs-root || exit 1
cat >squashfs-root/AppRun <<'APPRUN'
#!/bin/sh
[ -z "$APPIMAGE" ] || exit 1
printf '%s:%s\n' "$APPDIR" "$1"
APPRUN
chmod +x squashfs-root/AppRun
APPIMAGE
  image_digest="$(sha256_digest "$archive")"

  run arch_apps_release install fixture-app 1.0 https://publisher.example/fixture.AppImage "${image_digest%% *}" appimage fixture-app
  [ "$status" -eq 0 ]
  run env APPIMAGE=/unmanaged.AppImage "$ARCH_APPS_BIN_DIR/fixture-app" example
  [ "$status" -eq 0 ]
  [ "$output" = "$(realpath "$ARCH_APPS_RELEASE_DIR/fixture-app/1.0/squashfs-root"):example" ]
}

@test "doctor reports missing Arch releases without downloading them" {
  curl() {
    printf '%s\n' 'unexpected download'
    return 1
  }
  run arch_apps_release check fixture-tool 1.0 https://publisher.example/tool.tar.gz "$digest" tar.gz bin/fixture-tool
  [ "$status" -eq 1 ]
  output_has "fixture-tool 1.0 is not installed"
  output_lacks "unexpected download"
  [ ! -e "$ARCH_APPS_RELEASE_DIR" ]
}
