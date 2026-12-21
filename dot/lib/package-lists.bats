#!/usr/bin/env bats
# Package lists: Brewfile parsing and editing.

setup() {
  load "../tests/test-helpers"
  load_dot_for_test
  BREWFILE="$DOT_PACKAGES_DIR/bundle"
  cat >"$BREWFILE" <<'EOF'
# Base packages.
tap "example/tap", trusted: true

brew "bat"
brew "fd"

cask "ghostty"
EOF
}

teardown() {
  cleanup_dot_test
}

@test "parse_brewfile_entry reads formulas and casks, and skips comments and taps" {
  [ "$(parse_brewfile_entry 'brew "ripgrep"')" = $'brew\tripgrep' ]
  [ "$(parse_brewfile_entry '  cask "slack"')" = $'cask\tslack' ]
  assert_fails parse_brewfile_entry '# brew "commented"'
  assert_fails parse_brewfile_entry 'tap "example/tap", trusted: true'
  assert_fails parse_brewfile_entry ''
}

@test "package_list_add keeps formulas sorted and before casks" {
  package_list_add "$BREWFILE" brew cat
  package_list_add "$BREWFILE" brew zoxide
  package_list_add "$BREWFILE" cask arc

  [ "$(read_package_list "$BREWFILE" | tr '\t' ' ')" = $'brew bat\nbrew cat\nbrew fd\nbrew zoxide\ncask arc\ncask ghostty' ]
  grep -qx '# Base packages.' "$BREWFILE"
  grep -qx 'tap "example/tap", trusted: true' "$BREWFILE"
}

@test "package_list_remove removes one package and keeps other lines" {
  [ "$(package_list_entry_type "$BREWFILE" ghostty)" = cask ]
  package_list_remove "$BREWFILE" ghostty
  assert_fails grep -q ghostty "$BREWFILE"
  grep -qx 'brew "fd"' "$BREWFILE"
  grep -qx 'tap "example/tap", trusted: true' "$BREWFILE"

  cp "$BREWFILE" "$DOT_TEST_TMP/before"
  run package_list_remove "$BREWFILE" missing
  [ "$status" -eq 1 ]
  cmp -s "$BREWFILE" "$DOT_TEST_TMP/before"
}

@test "package_list_add sorts names by byte order in every locale" {
  LC_ALL=en_US.UTF-8 package_list_add "$BREWFILE" brew Zed
  LC_ALL=en_US.UTF-8 package_list_add "$BREWFILE" brew bat-extras

  [ "$(read_package_list "$BREWFILE" | cut -f 2 | paste -sd ' ' -)" = "Zed bat bat-extras fd ghostty" ]
}

# with_closed_stdout COMMAND...: every write to stdout fails, like a full disk.
with_closed_stdout() {
  "$@" >&-
}

@test "a failed write stops the new package list at once" {
  run with_closed_stdout print_package_list_with "$BREWFILE" brew cat
  [ "$status" -eq 1 ]
  run with_closed_stdout print_package_list_without "$BREWFILE" fd
  [ "$status" -eq 1 ]
}

@test "package_list_add and package_list_remove leave the list unchanged when the rewrite fails" {
  cp "$BREWFILE" "$DOT_TEST_TMP/before"
  # shellcheck disable=SC2329 # write_file_atomically calls these in place of the real writers
  print_package_list_with() {
    printf 'brew "half-written"\n'
    return 1
  }
  # shellcheck disable=SC2329
  print_package_list_without() { print_package_list_with; }

  assert_fails package_list_add "$BREWFILE" brew cat
  assert_fails package_list_remove "$BREWFILE" fd

  cmp -s "$BREWFILE" "$DOT_TEST_TMP/before"
  [ "$(find "$DOT_PACKAGES_DIR" -type f | wc -l | tr -d ' ')" = 1 ]
}

@test "the work Brewfile takes formulas only" {
  printf 'brew "kind"\ncask "slack"\n' >"$DOT_PACKAGES_DIR/bundle.work"
  run validate_work_brewfile "$DOT_PACKAGES_DIR/bundle.work"
  [ "$status" -eq 1 ]
  [[ "$output" == *"casks belong in packages/bundle"* ]] || false
}

@test "the tracked work Brewfile has no casks" {
  validate_work_brewfile "$DOTFILES_DIR/packages/bundle.work"
}

@test "package_list_names lists work only when its Brewfile exists" {
  [ "$(package_list_names)" = base ]
  touch "$DOT_PACKAGES_DIR/bundle.work"
  [ "$(package_list_names)" = $'base\nwork' ]
}

@test "package_list_file picks packages/apt on Ubuntu, which has no work list" {
  use_platform_for_test ubuntu
  [ "$(package_list_file base)" = "$DOT_PACKAGES_DIR/apt" ]
  run package_list_file work
  [ "$status" -eq 1 ]
  [[ "$output" == *"macOS only"* ]] || false
  touch "$DOT_PACKAGES_DIR/bundle.work"
  [ "$(package_list_names)" = base ]
}

@test "package_list_file picks packages/pacman on Arch, which has no work list" {
  use_platform_for_test arch
  [ "$(package_list_file base)" = "$DOT_PACKAGES_DIR/pacman" ]
  run package_list_file work
  [ "$status" -eq 1 ]
  output_has "The work package list is macOS only"
  touch "$DOT_PACKAGES_DIR/bundle.work"
  [ "$(package_list_names)" = base ]
}

@test "pacman lists take one name per line with comments and Arch's name characters" {
  local pacman_list="$DOT_PACKAGES_DIR/pacman"
  printf '# Base.\nbase-devel\n\nfd  # installs fd\nlib32-glibc\npython-pip@2\nr_base+x\n' >"$pacman_list"

  [ "$(package_list_format "$pacman_list")" = pacman ]
  [ "$(read_package_list "$pacman_list" | tr '\t' ' ')" = $'pacman base-devel\npacman fd\npacman lib32-glibc\npacman python-pip@2\npacman r_base+x' ]
  run parse_pacman_entry 'Bad Name'
  [ "$status" -eq 1 ]
  output_has "Ignoring invalid pacman package name: BadName"
  run parse_pacman_entry '-leading-hyphen'
  [ "$status" -eq 1 ]
  run parse_pacman_entry '.leading-dot'
  [ "$status" -eq 1 ]
}

@test "package_list_add and package_list_remove edit pacman lists in sorted order" {
  local pacman_list="$DOT_PACKAGES_DIR/pacman"
  printf '# Base.\nbat\nfd\n' >"$pacman_list"

  package_list_add "$pacman_list" pacman github-cli
  package_list_add "$pacman_list" pacman zoxide
  [ "$(cat "$pacman_list")" = $'# Base.\nbat\nfd\ngithub-cli\nzoxide' ]

  run package_list_add "$pacman_list" apt curl
  [ "$status" -eq 1 ]
  [ "$(cat "$pacman_list")" = $'# Base.\nbat\nfd\ngithub-cli\nzoxide' ]

  package_list_remove "$pacman_list" github-cli
  [ "$(cat "$pacman_list")" = $'# Base.\nbat\nfd\nzoxide' ]
}

@test "apt lists take one name per line with comments" {
  local apt_list="$DOT_PACKAGES_DIR/apt"
  printf '# Base.\nbat\n\nfd-find  # installs fdfind\nlibstdc++6\n' >"$apt_list"

  [ "$(read_package_list "$apt_list" | tr '\t' ' ')" = $'apt bat\napt fd-find\napt libstdc++6' ]
  run parse_apt_entry 'Bad Name'
  [ "$status" -eq 1 ]
}

@test "package_list_add and package_list_remove edit apt lists in sorted order" {
  local apt_list="$DOT_PACKAGES_DIR/apt"
  printf '# Base.\nbat\nfd-find\n' >"$apt_list"

  package_list_add "$apt_list" apt curl
  package_list_add "$apt_list" apt zoxide
  [ "$(cat "$apt_list")" = $'# Base.\nbat\ncurl\nfd-find\nzoxide' ]

  run package_list_add "$apt_list" cask slack
  [ "$status" -eq 1 ]

  package_list_remove "$apt_list" curl
  [ "$(cat "$apt_list")" = $'# Base.\nbat\nfd-find\nzoxide' ]

  # A new list is created on the first add.
  rm "$apt_list"
  package_list_add "$apt_list" apt jq
  [ "$(cat "$apt_list")" = jq ]
}
