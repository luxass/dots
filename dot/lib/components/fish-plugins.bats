#!/usr/bin/env bats
# Fish plugins: Fisher and the plugins in fish_plugins, against a stub fish
# that logs every call. A stub curl stands in for the Fisher download, so
# nothing reaches the network. fish_setup and component_fish_install are not
# called here: they read /etc/shells and can run chsh as root.
#
# On Bash 3.2 a failing [[ ]] fails a test only as its last command, so every
# [[ ]] here ends with `|| false`.
# shellcheck disable=SC2329 # the fish functions call the fish and curl stubs

setup() {
  load "../../tests/test-helpers"
  load_dot_for_test
  FISH_LOG="$DOT_TEST_TMP/fish"
  CURL_LOG="$DOT_TEST_TMP/curl"
  : >"$FISH_LOG"
  : >"$CURL_LOG"

  # What the stub fish reports. installed_plugins is `fisher list`, as
  # space-separated names.
  fisher_installed=true
  fisher_version="$FISHER_RELEASE_VERSION"
  installed_plugins=""
  failing_fish_command=""
  # What the stub curl writes to its -o file. Empty means the download fails.
  download_body='function fisher --argument-names cmd --description "A plugin manager for Fish"'
}

teardown() {
  cleanup_dot_test
}

# fish: log the call, fail the command named in failing_fish_command, and
# answer the commands dot runs from the variables above. Without Fisher,
# every fisher command is unknown, as in the real Fish.
fish() {
  printf '%s\n' "$*" >>"$FISH_LOG"
  [[ "$#" -eq 2 && "$1" == -c ]] || return 2
  [[ "$2" != "$failing_fish_command" ]] || return 1
  if [[ "$2" == fisher\ * && "$fisher_installed" != true ]]; then
    printf 'fish: Unknown command: fisher\n' >&2
    return 127
  fi
  case "$2" in
    'functions -q fisher') [[ "$fisher_installed" == true ]] ;;
    'fisher list') [[ -z "$installed_plugins" ]] || tr ' ' '\n' <<<"$installed_plugins" ;;
    'fisher update')
      # Fisher reads additional plugin names from non-terminal input.
      if IFS= read -r -t 1; then
        printf 'unexpected plugin from stdin\n' >>"$FISH_LOG"
      fi
      printf 'fisher update: plugin output\n'
      ;;
    'fisher --version') printf 'fisher, version %s\n' "$fisher_version" ;;
    *) return 127 ;;
  esac
}

# curl: log the call and write download_body to the -o file.
curl() {
  local output=""

  printf '%s\n' "$*" >>"$CURL_LOG"
  while [[ "$#" -gt 0 ]]; do
    if [[ "$1" == -o ]]; then
      output="$2"
      shift
    fi
    shift
  done
  [[ -n "$output" && -n "$download_body" ]] || return 22
  printf '%s\n' "$download_body" >"$output"
}

# want_plugins NAME...: write fish_plugins with one plugin on each line.
want_plugins() {
  mkdir -p "$(dirname "$FISH_PLUGINS_FILE")"
  printf '%s\n' "$@" >"$FISH_PLUGINS_FILE"
}

# fisher_updates: how many times `fisher update` ran.
fisher_updates() {
  grep -c -x -- '-c fisher update' "$FISH_LOG" || true
}

# fisher_function_files: every file in the directory of the Fisher function
# file, the downloaded file and any temporary file beside it.
fisher_function_files() {
  find "$(dirname "$(fish_fisher_file)")" -type f
}

@test "fish_plugins_wanted prints the plugins without comments and blank lines" {
  mkdir -p "$(dirname "$FISH_PLUGINS_FILE")"
  printf '%s\n' '# Plugins' 'jhillyerd/plugin-git' '' '  # an indented comment' '   ' 'patrickf1/fzf.fish' >"$FISH_PLUGINS_FILE"

  run fish_plugins_wanted
  [ "$status" -eq 0 ]
  [ "$output" = $'jhillyerd/plugin-git\npatrickf1/fzf.fish' ]
  [ ! -s "$FISH_LOG" ]
}

@test "fish_plugins_missing lists the wanted plugins that Fisher has not installed" {
  want_plugins patrickf1/fzf.fish jhillyerd/plugin-git jorgebucaran/nvm.fish
  # An installed plugin that the file does not list is not missing.
  installed_plugins="jhillyerd/plugin-git meaningful-ooo/sponge"

  run fish_plugins_missing
  [ "$status" -eq 0 ]
  [ "$output" = $'jorgebucaran/nvm.fish\npatrickf1/fzf.fish' ]
}

@test "fish_plugins_missing ignores a version such as @v1 in fisher list" {
  want_plugins jhillyerd/plugin-git jorgebucaran/nvm.fish
  installed_plugins="jhillyerd/plugin-git@v1 jorgebucaran/nvm.fish@2.2.x"

  run fish_plugins_missing
  [ "$status" -eq 0 ]
  [ -z "$output" ]
}

@test "fish_plugins_missing compares names as Fisher stores them: no version, in lowercase" {
  # A pinned or mixed-case entry in fish_plugins is the plugin that Fisher lists in lowercase.
  want_plugins 'jorgebucaran/nvm.fish@2.2.x' 'PatrickF1/fzf.fish' jhillyerd/plugin-git
  installed_plugins="jorgebucaran/nvm.fish patrickf1/fzf.fish"

  run fish_plugins_missing
  [ "$status" -eq 0 ]
  [ "$output" = jhillyerd/plugin-git ]
}

@test "fish_install_plugins does nothing without a plugins file" {
  fisher_installed=false

  run fish_install_plugins
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$FISH_LOG" ]
}

@test "fish_install_plugins fails when Fisher is missing" {
  want_plugins jhillyerd/plugin-git
  fisher_installed=false

  run fish_install_plugins
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Fisher is missing"* ]] || false
  [ "$(fisher_updates)" -eq 0 ]
}

@test "fish_install_plugins does not run fisher update when every plugin is installed" {
  want_plugins jhillyerd/plugin-git
  installed_plugins="jhillyerd/plugin-git"

  run fish_install_plugins
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ "$(fisher_updates)" -eq 0 ]

  DOT_VERBOSE=true run fish_install_plugins
  [ "$status" -eq 0 ]
  [[ "$output" == *"Fish plugins are installed"* ]] || false
  [ "$(fisher_updates)" -eq 0 ]
}

@test "fish_install_plugins runs fisher update once when a plugin is missing" {
  want_plugins jhillyerd/plugin-git patrickf1/fzf.fish jorgebucaran/nvm.fish
  installed_plugins="jhillyerd/plugin-git"

  run fish_install_plugins
  [ "$status" -eq 0 ]
  [[ "$output" == *"Installing Fish plugins: jorgebucaran/nvm.fish patrickf1/fzf.fish"*"✓ Fish plugins installed"* ]] || false
  # Fisher's own output stays out of dot's.
  [[ "$output" != *"plugin output"* ]] || false
  [ "$(fisher_updates)" -eq 1 ]
}

@test "Fisher gets no caller input during plugin install or update" {
  want_plugins jhillyerd/plugin-git

  fish_install_plugins <<<"caller input"
  fish_update_plugins <<<"caller input"
  [ "$(fisher_updates)" -eq 2 ]
  assert_fails grep -q 'unexpected plugin from stdin' "$FISH_LOG"
}

@test "fish_install_plugins reports a failed fisher update" {
  want_plugins jhillyerd/plugin-git
  failing_fish_command='fisher update'

  run fish_install_plugins
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to install Fish plugins"* ]] || false
  [[ "$output" != *"Fish plugins installed"* ]] || false
  [ "$(fisher_updates)" -eq 1 ]
}

@test "fish_update_plugins runs fisher update even when every plugin is installed" {
  want_plugins jhillyerd/plugin-git
  installed_plugins="jhillyerd/plugin-git"

  run fish_update_plugins
  [ "$status" -eq 0 ]
  [ "$output" = "ℹ Updating Fish plugins" ]
  [ "$(fisher_updates)" -eq 1 ]
}

@test "fish_update_plugins does nothing without a plugins file" {
  run fish_update_plugins
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$FISH_LOG" ]
}

@test "fish_update_plugins warns, without failing, when Fisher is missing" {
  want_plugins jhillyerd/plugin-git
  fisher_installed=false

  run fish_update_plugins
  [ "$status" -eq 0 ]
  output_has "Fisher is missing; Fish plugins were not updated"
  [ "$(fisher_updates)" -eq 0 ]
}

@test "fish_update_plugins reports a failed fisher update" {
  want_plugins jhillyerd/plugin-git
  installed_plugins="jhillyerd/plugin-git"
  failing_fish_command='fisher update'

  run fish_update_plugins
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to update Fish plugins"* ]] || false
}

@test "fish check passes without a plugins file, and when every plugin is installed" {
  fisher_installed=false
  run component_fish_check
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$FISH_LOG" ]

  fisher_installed=true
  want_plugins jhillyerd/plugin-git
  installed_plugins="jhillyerd/plugin-git"
  run component_fish_check
  [ "$status" -eq 0 ]
  [ "$output" = "✓ Fish plugins" ]
}

@test "fish check fails when Fisher is missing" {
  want_plugins jhillyerd/plugin-git
  fisher_installed=false

  run component_fish_check
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Fisher is missing; run 'dot init --only packages,fish'" ]
}

@test "fish check names the plugins that are not installed and installs nothing" {
  want_plugins jhillyerd/plugin-git patrickf1/fzf.fish jorgebucaran/nvm.fish
  installed_plugins="jhillyerd/plugin-git"

  run component_fish_check
  [ "$status" -eq 1 ]
  [ "$output" = "✗ Fish plugins not installed: jorgebucaran/nvm.fish patrickf1/fzf.fish; run 'dot init --only fish'" ]
  [ "$(fisher_updates)" -eq 0 ]
}

@test "fish_fisher_file is under XDG_DATA_HOME, or ~/.local/share without it" {
  [ "$(fish_fisher_file)" = "$XDG_DATA_HOME/fisher/functions/fisher.fish" ]

  unset XDG_DATA_HOME
  [ "$(fish_fisher_file)" = "$HOME/.local/share/fisher/functions/fisher.fish" ]
}

@test "fish_install_fisher does nothing on macOS" {
  fisher_installed=false

  run fish_install_fisher
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$CURL_LOG" ]
  [ ! -s "$FISH_LOG" ]
  [ ! -e "$(fish_fisher_file)" ]
}

@test "fish_install_fisher on Ubuntu downloads the pinned Fisher to the function file" {
  local file
  use_platform_for_test ubuntu
  fisher_installed=false
  file="$(fish_fisher_file)"

  run fish_install_fisher
  [ "$status" -eq 0 ]
  [[ "$output" == *"✓ Fisher $FISHER_RELEASE_VERSION installed"* ]] || false
  [ "$(cat "$file")" = "$download_body" ]
  [ "$(fisher_function_files)" = "$file" ]
  # One HTTPS-only download of the pinned version, to a temporary file beside
  # the function file.
  [ "$(wc -l <"$CURL_LOG" | tr -d ' ')" = 1 ]
  [[ "$(<"$CURL_LOG")" == *"--proto =https"*" -o $file."*" $FISHER_RELEASE_URL" ]] || false
  [[ "$FISHER_RELEASE_URL" == https://*"/$FISHER_RELEASE_VERSION/functions/fisher.fish" ]] || false
}

@test "fish_install_fisher on Ubuntu skips the download when the pinned version is installed" {
  use_platform_for_test ubuntu

  run fish_install_fisher
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$CURL_LOG" ]

  DOT_VERBOSE=true run fish_install_fisher
  [ "$status" -eq 0 ]
  [[ "$output" == *"Fisher $FISHER_RELEASE_VERSION is installed"* ]] || false
  [ ! -s "$CURL_LOG" ]
}

@test "fish_install_fisher on Ubuntu replaces another Fisher version" {
  local file
  use_platform_for_test ubuntu
  fisher_version="0.0.1"
  file="$(fish_fisher_file)"
  mkdir -p "$(dirname "$file")"
  printf 'function fisher --description "an older Fisher"\n' >"$file"

  run fish_install_fisher
  [ "$status" -eq 0 ]
  [ "$(cat "$file")" = "$download_body" ]
  [ "$(fisher_function_files)" = "$file" ]
}

@test "fish_install_fisher refuses a download that does not define the fisher function" {
  local file
  use_platform_for_test ubuntu
  fisher_version="0.0.1"
  download_body='<html><body>404: Not Found</body></html>'
  file="$(fish_fisher_file)"
  mkdir -p "$(dirname "$file")"
  printf 'function fisher --description "an older Fisher"\n' >"$file"

  run fish_install_fisher
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to download Fisher $FISHER_RELEASE_VERSION"* ]] || false
  [[ "$output" != *"Fisher $FISHER_RELEASE_VERSION installed"* ]] || false
  # The older Fisher stays, and no temporary file is left beside it.
  [ "$(cat "$file")" = 'function fisher --description "an older Fisher"' ]
  [ "$(fisher_function_files)" = "$file" ]
}

@test "fish_install_fisher fails when the download fails and leaves no temporary file" {
  use_platform_for_test ubuntu
  fisher_installed=false
  download_body=""

  run fish_install_fisher
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to download Fisher $FISHER_RELEASE_VERSION"* ]] || false
  [ "$(wc -l <"$CURL_LOG" | tr -d ' ')" = 1 ]
  [ -z "$(fisher_function_files)" ]
}

@test "fish update on Ubuntu stops before the plugins when the Fisher download fails" {
  use_platform_for_test ubuntu
  want_plugins jhillyerd/plugin-git
  fisher_version="0.0.1"
  download_body=""

  run component_fish_update
  [ "$status" -eq 1 ]
  [[ "$output" == *"✗ Failed to download Fisher $FISHER_RELEASE_VERSION"* ]] || false
  [ "$(fisher_updates)" -eq 0 ]
}

@test "fish_install_fisher on Arch Linux downloads nothing: Fisher comes from pacman" {
  use_platform_for_test arch
  fisher_installed=false

  run fish_install_fisher
  [ "$status" -eq 0 ]
  [ -z "$output" ]
  [ ! -s "$CURL_LOG" ]
  [ ! -e "$(fish_fisher_file)" ]
}

@test "fish_install_fisher on Arch Linux preserves edited Fisher files even without a system copy" {
  local file plugin_function
  use_platform_for_test arch
  fisher_installed=false
  file="$(fish_fisher_file)"
  plugin_function="$(dirname "$file")/gdv.fish"
  mkdir -p "$(dirname "$file")"
  printf 'function fisher --description "the pinned download"\n' >"$file"
  printf 'function gdv\nend\n' >"$plugin_function"

  run fish_install_fisher
  [ "$status" -eq 0 ]
  output_has "can hide Fisher from pacman"
  [ "$(<"$file")" = 'function fisher --description "the pinned download"' ]
  [ -f "$plugin_function" ]
  [ ! -s "$CURL_LOG" ]
}

@test "Arch leaves a Fisher symlink intact even when its target is absent" {
  use_platform_for_test arch
  local file
  file="$(fish_fisher_file)"
  mkdir -p "$(dirname "$file")"
  ln -s "$HOME/custom" "$file"
  run fish_install_fisher
  [ "$status" -eq 0 ]
  output_has "can hide Fisher from pacman"
  [ "$(readlink "$file")" = "$HOME/custom" ]
  [ ! -s "$CURL_LOG" ]
}

@test "fish update on macOS updates the plugins without a download" {
  want_plugins jhillyerd/plugin-git
  installed_plugins="jhillyerd/plugin-git"

  run component_fish_update
  [ "$status" -eq 0 ]
  [ "$(fisher_updates)" -eq 1 ]
  [ ! -s "$CURL_LOG" ]
}
