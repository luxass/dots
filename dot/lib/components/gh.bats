#!/usr/bin/env bats
# GitHub CLI extensions: gh and sfw are stubs that record every call, and
# DOT_GH_EXTENSIONS_FILE names a fixture in place of the tracked extensions.txt.
# Nothing is installed or upgraded.
# shellcheck disable=SC2329 # the gh functions call the command stubs

setup() {
  load "../../tests/test-helpers"
  use_temporary_home
  EXTENSION_LIST="$DOT_TEST_TMP/extensions.txt"
  export DOT_GH_EXTENSIONS_FILE="$EXTENSION_LIST"
  load_dot_for_test
  COMMAND_LOG="$DOT_TEST_TMP/commands"
  : >"$COMMAND_LOG"
  # Sorted and without duplicates: acme/gh-alpha, acme/gh-beta, zed/gh-gamma.
  cat >"$EXTENSION_LIST" <<'EOF'
# GitHub CLI extension sources.
zed/gh-gamma

  acme/gh-beta  # indented, with a trailing comment
acme/gh-alpha
acme/gh-beta
EOF

  # What the stub gh reports. installed_extensions holds space-separated owner/repo names.
  logged_in=true
  login_error="You are not logged into any GitHub hosts. To log in, run: gh auth login"
  installed_extensions=""
  failing_gh_call=""
  failing_sfw_call=""
  sfw_reads_stdin=false
}

teardown() {
  cleanup_dot_test
}

# gh: log the call, fail the one named in failing_gh_call, and answer the login and list
# queries from the variables above. Like the real gh, it prints tab-separated columns unless
# GH_FORCE_TTY asks for a terminal table.
gh() {
  local source separator=$'\t'

  printf 'gh %s\n' "$*" >>"$COMMAND_LOG"
  [[ "$*" != "$failing_gh_call" ]] || return 1
  case "$*" in
    'auth status')
      [[ "$logged_in" == true ]] || {
        printf '%s\n' "$login_error" >&2
        return 1
      }
      ;;
    'auth login') logged_in=true ;;
    'extension list')
      [[ -z "${GH_FORCE_TTY:-}" ]] || separator='  '
      for source in $installed_extensions; do
        printf 'gh %s%s%s%sv1.0.0\n' "${source##*/gh-}" "$separator" "$source" "$separator"
      done
      ;;
  esac
}

# sfw: log the call and fail the one named in failing_sfw_call. It never calls the stub gh,
# so an install or upgrade in the log without the sfw prefix did not go through Socket Firewall.
sfw() {
  printf 'sfw %s\n' "$*" >>"$COMMAND_LOG"
  [[ "$sfw_reads_stdin" != true ]] || cat >/dev/null
  [[ "$*" != "$failing_sfw_call" ]] || return 1
}

# extension_changes: the calls that change the machine.
extension_changes() {
  grep -E 'extension (install|upgrade|remove)' "$COMMAND_LOG" || true
}

# without_command NAME COMMAND...: run COMMAND on a machine that has no NAME. The stub is
# gone and PATH names a directory that does not exist, so an installed gh or sfw is out of
# reach too.
without_command() {
  (
    unset -f "$1"
    shift
    PATH="$DOT_TEST_TMP/no-commands/bin"
    "$@"
  )
}

# link_preferences: the ~/.config/gh/config.yml link that dot stow makes.
link_preferences() {
  mkdir -p "$HOME/.config/gh"
  ln -s "$STOW_DIR/gh/.config/gh/config.yml" "$HOME/.config/gh/config.yml"
}

@test "gh_extension_sources ignores comments and blank lines and prints each source once, sorted" {
  run gh_extension_sources
  [ "$status" -eq 0 ]
  [ "$output" = $'acme/gh-alpha\nacme/gh-beta\nzed/gh-gamma' ]
}

@test "gh install warns and installs nothing when gh is not logged in" {
  logged_in=false

  run component_gh_install
  [ "$status" -eq 0 ]
  output_has "GitHub CLI is not logged in; run 'gh auth login', then 'dot init --only gh'"
  # Listing extensions needs a login too, so the login check is the only call.
  [ "$(cat "$COMMAND_LOG")" = 'gh auth status' ]
}

@test "gh install fails with a clear message when gh or sfw is missing" {
  run without_command gh component_gh_install
  [ "$status" -eq 1 ]
  output_has "GitHub CLI extension setup requires gh and sfw; run 'dot init'"

  run without_command sfw component_gh_install
  [ "$status" -eq 1 ]
  output_has "GitHub CLI extension setup requires gh and sfw; run 'dot init'"
  [ -z "$(extension_changes)" ]
}

@test "gh install installs only the listed extensions that are not installed, each through sfw" {
  installed_extensions="acme/gh-beta other/gh-unlisted"

  run component_gh_install
  [ "$status" -eq 0 ]
  output_has "Installing GitHub CLI extension: acme/gh-alpha"
  [ "$(extension_changes)" = $'sfw gh extension install acme/gh-alpha\nsfw gh extension install zed/gh-gamma' ]
}

@test "gh install installs nothing when every listed extension is installed" {
  installed_extensions="acme/gh-alpha acme/gh-beta zed/gh-gamma"

  run component_gh_install
  [ "$status" -eq 0 ]
  [ -z "$(extension_changes)" ]
}

@test "gh install stops at the first failed install with an error" {
  failing_sfw_call='gh extension install acme/gh-beta'

  run component_gh_install
  [ "$status" -eq 1 ]
  output_has "Failed to install GitHub CLI extension: acme/gh-beta"
  # zed/gh-gamma comes after the failure and is not tried.
  [ "$(extension_changes)" = $'sfw gh extension install acme/gh-alpha\nsfw gh extension install acme/gh-beta' ]
}

@test "gh install treats a failed gh extension list as an error, not as nothing missing" {
  failing_gh_call='extension list'

  run component_gh_install
  [ "$status" -eq 1 ]
  output_has "Could not read installed GitHub CLI extensions"
  [ -z "$(extension_changes)" ]
}

@test "gh install finds the installed extensions when GH_FORCE_TTY asks gh for a terminal table" {
  installed_extensions="acme/gh-alpha acme/gh-beta zed/gh-gamma"

  GH_FORCE_TTY=100% run component_gh_install
  [ "$status" -eq 0 ]
  [ -z "$(extension_changes)" ]
}

@test "gh has nothing to install, upgrade, or report when the list holds only comments" {
  printf '# No extensions yet.\n\n' >"$EXTENSION_LIST"
  installed_extensions="other/gh-unlisted"
  link_preferences

  DOT_YES=true run component_gh_update
  [ "$status" -eq 0 ]
  output_lacks "Update managed GitHub CLI extensions?"
  [ -z "$(extension_changes)" ]

  run component_gh_check
  [ "$status" -eq 0 ]
  output_has "✓ GitHub CLI extensions"
}

@test "gh update installs missing extensions first and upgrades nothing without a yes" {
  installed_extensions="acme/gh-alpha"

  # Without a terminal the answer is no.
  run component_gh_update
  [ "$status" -eq 0 ]
  output_has "Update managed GitHub CLI extensions?"
  [ "$(extension_changes)" = $'sfw gh extension install acme/gh-beta\nsfw gh extension install zed/gh-gamma' ]
}

@test "gh update upgrades every listed extension by its short name through sfw after a yes" {
  installed_extensions="acme/gh-alpha acme/gh-beta other/gh-unlisted zed/gh-gamma"

  DOT_YES=true run component_gh_update
  [ "$status" -eq 0 ]
  output_has "✓ GitHub CLI extensions updated"
  [ "$(extension_changes)" = $'sfw gh extension upgrade gh-alpha\nsfw gh extension upgrade gh-beta\nsfw gh extension upgrade gh-gamma' ]
}

@test "gh update reaches every extension when sfw reads stdin" {
  installed_extensions="acme/gh-alpha"
  sfw_reads_stdin=true

  DOT_YES=true run component_gh_update </dev/null
  [ "$status" -eq 0 ]
  [ "$(extension_changes | grep -c ' install ')" = 2 ]
  [ "$(extension_changes | grep -c ' upgrade ')" = 3 ]
}

@test "gh update stops at the first failed upgrade with an error" {
  installed_extensions="acme/gh-alpha acme/gh-beta zed/gh-gamma"
  failing_sfw_call='gh extension upgrade gh-beta'

  DOT_YES=true run component_gh_update
  [ "$status" -eq 1 ]
  output_has "Failed to update GitHub CLI extension: acme/gh-beta"
  output_lacks "GitHub CLI extensions updated"
  [ "$(extension_changes)" = $'sfw gh extension upgrade gh-alpha\nsfw gh extension upgrade gh-beta' ]
}

@test "gh update stops before the upgrade question when an install fails" {
  failing_sfw_call='gh extension install acme/gh-alpha'

  DOT_YES=true run component_gh_update
  [ "$status" -eq 1 ]
  output_lacks "Update managed GitHub CLI extensions?"
  [ "$(extension_changes)" = 'sfw gh extension install acme/gh-alpha' ]
}

@test "gh update asks nothing and upgrades nothing when gh is not logged in" {
  logged_in=false

  DOT_YES=true run component_gh_update
  [ "$status" -eq 0 ]
  output_has "GitHub CLI is not logged in"
  output_lacks "Update managed GitHub CLI extensions?"
  [ -z "$(extension_changes)" ]
}

@test "gh check fails when gh is missing" {
  run without_command gh component_gh_check
  [ "$status" -eq 1 ]
  output_has "GitHub CLI is missing; run 'dot init'"
}

@test "gh check reports missing extensions as a failure and names the fix" {
  installed_extensions="acme/gh-beta"
  link_preferences

  run component_gh_check
  [ "$status" -eq 1 ]
  output_has "✓ GitHub CLI preferences"
  output_has "GitHub CLI extensions missing: acme/gh-alpha zed/gh-gamma; run 'dot init --only gh'"
  # The check reports; it never installs.
  [ -z "$(extension_changes)" ]
}

@test "gh check passes when the preferences link and every listed extension are in place" {
  installed_extensions="acme/gh-alpha acme/gh-beta other/gh-unlisted zed/gh-gamma"
  link_preferences

  run component_gh_check
  [ "$status" -eq 0 ]
  output_has "✓ GitHub CLI preferences" "✓ GitHub CLI extensions"
}

@test "gh check names the directory gh reads when GH_CONFIG_DIR or XDG_CONFIG_HOME redirects it" {
  installed_extensions="acme/gh-alpha acme/gh-beta zed/gh-gamma"
  link_preferences

  # The managed link is in place, but gh would read another directory.
  GH_CONFIG_DIR="$DOT_TEST_TMP/gh-elsewhere" run component_gh_check
  [ "$status" -eq 1 ]
  output_has "GitHub CLI reads its preferences from $DOT_TEST_TMP/gh-elsewhere, not the managed ~/.config/gh"
  output_lacks "dot stow"

  XDG_CONFIG_HOME="$DOT_TEST_TMP/xdg" run component_gh_check
  [ "$status" -eq 1 ]
  output_has "GitHub CLI reads its preferences from $DOT_TEST_TMP/xdg/gh"

  # A link to the tracked file in the redirected directory is accepted.
  mkdir -p "$DOT_TEST_TMP/gh-elsewhere"
  ln -s "$STOW_DIR/gh/.config/gh/config.yml" "$DOT_TEST_TMP/gh-elsewhere/config.yml"
  GH_CONFIG_DIR="$DOT_TEST_TMP/gh-elsewhere" run component_gh_check
  [ "$status" -eq 0 ]
  output_has "✓ GitHub CLI preferences"
}

@test "gh check fails when the preferences link is missing, with every extension installed" {
  installed_extensions="acme/gh-alpha acme/gh-beta zed/gh-gamma"

  run component_gh_check
  [ "$status" -eq 1 ]
  output_has "GitHub CLI preferences is missing at ~/.config/gh/config.yml; run 'dot stow'"
  output_has "✓ GitHub CLI extensions"
}

@test "gh check warns about a missing login and judges only the preferences link" {
  logged_in=false
  link_preferences

  run component_gh_check
  [ "$status" -eq 0 ]
  output_has "GitHub CLI is not logged in"
  output_lacks "GitHub CLI extensions"
  assert_fails grep -q 'extension list' "$COMMAND_LOG"

  rm "$HOME/.config/gh/config.yml"
  run component_gh_check
  [ "$status" -eq 1 ]
  output_has "GitHub CLI preferences is missing"
}

@test "gh check treats a failed gh extension list as an error" {
  failing_gh_call='extension list'
  link_preferences

  run component_gh_check
  [ "$status" -eq 1 ]
  output_has "Could not read installed GitHub CLI extensions"
  output_lacks "✓ GitHub CLI extensions"
}

@test "gh pending tells a missing login from a login it cannot check" {
  probe_person_step gh
  [ "$PERSON_STEP_STATE" = "done" ]

  logged_in=false
  probe_person_step gh
  [ "$PERSON_STEP_STATE" = pending ]

  login_error="Timeout trying to log in to github.com"
  probe_person_step gh
  [ "$PERSON_STEP_STATE" = unknown ]
}

@test "gh finish logs in and then installs the extensions that were skipped" {
  logged_in=false
  component_gh_finish
  [ "$(extension_changes | grep -c ' install ')" = 3 ]
}

@test "gh finish installs nothing when the login fails" {
  logged_in=false
  failing_gh_call='auth login'
  run component_gh_finish
  [ "$status" -eq 1 ]
  [ -z "$(extension_changes)" ]
}
