#!/usr/bin/env bats

load '../../tests/test-helpers'

setup() {
  load_dot_for_test
  mkdir -p "$DOT_FONTS_SOURCE_DIR"
}

teardown() {
  cleanup_dot_test
}

@test "fonts skips an empty source directory" {
  run component_fonts_install
  [ "$status" -eq 0 ]
  output_has "No local font files"
  [ ! -e "$DOT_FONTS_INSTALL_DIR" ]
}

@test "fonts clones the private repo after approval and installs its prebuilt faces" {
  rmdir "$DOT_FONTS_SOURCE_DIR"
  DOT_YES=true
  # shellcheck disable=SC2329 # component_fonts_install calls this stub.
  git() {
    local face
    [ "$1" = clone ] || return 1
    [ "$5" = git@github.com:luxass/fonts.git ] || return 1
    mkdir -p "$6/.git" "$6/dist" || return 1
    for face in "${DOT_RELAY_MONO_FACES[@]}"; do
      printf '%s' "${face##*/}" >"$face" || return 1
    done
  }
  component_fonts_install
  for face in "${DOT_RELAY_MONO_FACES[@]}"; do
    cmp "$face" "$DOT_FONTS_INSTALL_DIR/${face##*/}"
  done

  git() { return 1; }
  component_fonts_install
}

@test "fonts reports missing prebuilt faces without installing a partial family" {
  mkdir -p "$DOT_FONTS_SOURCE_DIR/.git"
  run component_fonts_check
  [ "$status" -eq 1 ]
  output_has "Missing or invalid prebuilt font dist/RelayMono-Regular.ttf"

  mkdir -p "$DOT_FONTS_SOURCE_DIR/dist" "$DOT_FONTS_INSTALL_DIR"
  printf keep >"$DOT_FONTS_INSTALL_DIR/RelayMono-Regular.ttf"
  printf partial >"$DOT_FONTS_SOURCE_DIR/dist/RelayMono-Italic.ttf"

  run component_fonts_install
  [ "$status" -eq 1 ]
  output_has "Missing or invalid prebuilt font dist/RelayMono-Regular.ttf"
  [ "$(<"$DOT_FONTS_INSTALL_DIR/RelayMono-Regular.ttf")" = keep ]
  [ ! -e "$DOT_FONTS_INSTALL_DIR/RelayMono-Italic.ttf" ]
}

@test "fonts installs OTF and TTF files without replacing existing fonts" {
  printf regular >"$DOT_FONTS_SOURCE_DIR/Test Font.otf"
  printf italic >"$DOT_FONTS_SOURCE_DIR/Test Italic.ttf"
  printf ignored >"$DOT_FONTS_SOURCE_DIR/Test Font.woff2"
  run component_fonts_check
  [ "$status" -eq 1 ]
  output_has "Missing font Test Font.otf"

  mkdir -p "$DOT_FONTS_INSTALL_DIR"
  printf existing >"$DOT_FONTS_INSTALL_DIR/Test Font.otf"
  component_fonts_install
  [ "$(<"$DOT_FONTS_INSTALL_DIR/Test Font.otf")" = existing ]
  cmp "$DOT_FONTS_SOURCE_DIR/Test Italic.ttf" "$DOT_FONTS_INSTALL_DIR/Test Italic.ttf"
  [ ! -e "$DOT_FONTS_INSTALL_DIR/Test Font.woff2" ]
}

@test "fonts leaves no partial destination when copying fails" {
  printf original >"$DOT_FONTS_SOURCE_DIR/Test.ttf"
  mkdir -p "$DOT_FONTS_INSTALL_DIR"
  printf existing >"$DOT_FONTS_INSTALL_DIR/Existing.otf"
  install() {
    printf partial >"$4"
    return 1
  }
  run component_fonts_install
  [ "$status" -eq 1 ]
  output_has "Could not install font Test.ttf"
  [ ! -e "$DOT_FONTS_INSTALL_DIR/Test.ttf" ]
  [ "$(<"$DOT_FONTS_INSTALL_DIR/Existing.otf")" = existing ]
  [ "$(find "$DOT_FONTS_INSTALL_DIR" -type f | wc -l | tr -d ' ')" -eq 1 ]
}
