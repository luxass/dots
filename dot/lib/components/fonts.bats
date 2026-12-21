#!/usr/bin/env bats

load '../../tests/test-helpers'

setup() {
  load_dot_for_test
  DOT_FONTS_INSTALL_DIR="$HOME/Library/Fonts"
  mkdir -p "$DOT_FONTS_SOURCE_DIR"
}

teardown() {
  cleanup_dot_test
}

@test "Linux installs to XDG fonts and refreshes the cache only after changes" {
  use_platform_for_test ubuntu
  fc-cache() { printf '%s\n' "$*" >>"$HOME/cache.log"; }
  printf face >"$DOT_FONTS_SOURCE_DIR/Example.ttf"
  component_fonts_install
  use_platform_for_test arch
  component_fonts_update
  cmp "$DOT_FONTS_SOURCE_DIR/Example.ttf" "$XDG_DATA_HOME/fonts/Example.ttf"
  [ "$(<"$HOME/cache.log")" = "-f $XDG_DATA_HOME/fonts" ]
  [ ! -e "$DOT_FONTS_INSTALL_DIR" ]
  unset XDG_DATA_HOME
  [ "$(fonts_install_dir)" = "$HOME/.local/share/fonts" ]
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

  # shellcheck disable=SC2329 # component_fonts_install calls this stub.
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
  # shellcheck disable=SC2329 # fonts_install_file calls this stub.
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

# write_relay_mono_dist TEXT: give every prebuilt face the content TEXT-<file name>.
write_relay_mono_dist() {
  local face
  mkdir -p "$DOT_FONTS_SOURCE_DIR/.git" "$DOT_FONTS_SOURCE_DIR/dist" || return 1
  for face in "${DOT_RELAY_MONO_FACES[@]}"; do
    printf '%s-%s' "$1" "${face##*/}" >"$face" || return 1
  done
}

@test "fonts replaces outdated Relay Mono faces and keeps other installed fonts" {
  write_relay_mono_dist old
  printf mine >"$DOT_FONTS_SOURCE_DIR/Test Font.otf"
  component_fonts_install
  printf existing >"$DOT_FONTS_INSTALL_DIR/Test Font.otf"

  write_relay_mono_dist new
  run component_fonts_check
  [ "$status" -eq 1 ]
  output_has "Outdated font RelayMono-Regular.ttf. Run dot update --only fonts."
  output_lacks "Test Font.otf"

  run component_fonts_install
  [ "$status" -eq 0 ]
  output_has "Updated font RelayMono-BoldItalic.ttf"
  output_has "Relaunch Rex"
  for face in "${DOT_RELAY_MONO_FACES[@]}"; do
    cmp "$face" "$DOT_FONTS_INSTALL_DIR/${face##*/}"
  done
  [ "$(<"$DOT_FONTS_INSTALL_DIR/Test Font.otf")" = existing ]
  backup="$(find "$BACKUP_ROOT" -name RelayMono-Regular.ttf)"
  [ "$(<"$backup")" = old-RelayMono-Regular.ttf ] || false

  run component_fonts_install
  [ "$status" -eq 0 ]
  output_lacks "Updated font"
  output_lacks "Relaunch Rex"
}

@test "fonts keeps the installed face when replacing it fails" {
  write_relay_mono_dist old
  component_fonts_install
  write_relay_mono_dist new
  # shellcheck disable=SC2329 # fonts_install_file calls this stub.
  install() {
    printf partial >"$4"
    return 1
  }
  run component_fonts_install
  [ "$status" -eq 1 ]
  output_has "Could not install font RelayMono-Regular.ttf"
  [ "$(<"$DOT_FONTS_INSTALL_DIR/RelayMono-Regular.ttf")" = old-RelayMono-Regular.ttf ] || false
  [ -z "$(find "$DOT_FONTS_INSTALL_DIR" -name '.dot-font.*')" ] || false
}

@test "fonts update pulls a clean checkout before it installs" {
  write_relay_mono_dist old
  component_fonts_install
  # shellcheck disable=SC2329 # fonts_pull_source calls this stub.
  git() {
    [ "$1" = -C ] || return 1
    case "$3" in
      status) return 0 ;;
      pull) write_relay_mono_dist new ;;
      *) return 1 ;;
    esac
  }
  run component_fonts_update
  [ "$status" -eq 0 ]
  output_has "Updated font RelayMono-Italic.ttf"
  [ "$(<"$DOT_FONTS_INSTALL_DIR/RelayMono-Italic.ttf")" = new-RelayMono-Italic.ttf ] || false
}

@test "fonts update skips the pull for local changes and installs after a failed pull" {
  write_relay_mono_dist old
  # shellcheck disable=SC2329 # fonts_pull_source calls this stub.
  git() {
    case "$3" in
      status) printf ' M dist/RelayMono-Regular.ttf\n' ;;
      *) return 1 ;;
    esac
  }
  run component_fonts_update
  [ "$status" -eq 0 ]
  output_has "has local changes. Skipping git pull."
  cmp "$DOT_FONTS_SOURCE_DIR/dist/RelayMono-Regular.ttf" "$DOT_FONTS_INSTALL_DIR/RelayMono-Regular.ttf"

  # shellcheck disable=SC2329 # fonts_pull_source calls this stub.
  git() {
    case "$3" in
      status) return 0 ;;
      *) return 1 ;;
    esac
  }
  run component_fonts_update
  [ "$status" -eq 0 ]
  output_has "Could not pull the font repository. Installing its current files."
}
