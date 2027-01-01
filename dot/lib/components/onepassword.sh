# shellcheck shell=bash
# On macOS, Homebrew installs the app and CLI (packages/bundle); this component
# only reports app preferences there. On Linux it also installs both.
define_component onepassword optional "1Password app, CLI, and preferences"

# 1Password's signing key for the app tarball and op.
readonly ONEPASSWORD_SIGNING_KEY="3FEF9748469ADBE15DA7CA80AC2D62742012EA22"
readonly ONEPASSWORD_KEY_URL="https://downloads.1password.com/linux/keys/1password.asc"

# The app preferences every desktop should have, as 1Password names them in
# settings.json ("sshAuthorizatonModel" is 1Password's spelling). The app signs
# these settings and resets edited ones when it unlocks, so dot only reports
# differences; you change them in the app. "default" is the documented value
# when the key is missing; without it, a missing key is reported as not set.
# See onepassword.md#preferences.
readonly ONEPASSWORD_PREFERENCES='[
  {"key": "security.autolock.minutes", "value": 60, "where": "Settings > Security > Auto-lock"},
  {"key": "security.autolock.onDeviceLock", "value": true, "where": "Settings > Security > Lock when device locks or sleeps"},
  {"key": "security.authenticatedUnlock.enabled", "value": true, "where": "Settings > Security > Touch ID or system authentication unlock"},
  {"key": "sshAgent.enabled", "value": true, "default": false, "where": "Settings > Developer > Use the SSH agent"},
  {"key": "sshAgent.sshAuthorizatonModel", "value": "application", "default": "application", "where": "Settings > Developer > Ask for approval: Once for each app"},
  {"key": "sshAgent.sshSessionDuration", "value": "8h", "default": "8h", "where": "Settings > Developer > Approval lasts: 8 hours"},
  {"key": "developers.experience.enabled", "value": true, "where": "Settings > Developer > 1Password Developer"},
  {"key": "developers.experience.activityLog.enabled", "value": false, "where": "Settings > Developer > activity log"},
  {"key": "developers.cliSharedLockState.enabled", "value": true, "where": "Settings > Developer > Integrate with 1Password CLI"},
  {"key": "passwordGenerator.size.characters", "value": 50, "where": "password generator length"},
  {"key": "passwordGenerator.includeSymbols", "value": false, "where": "password generator symbols"},
  {"key": "sshKeygen.type", "value": "ssh-keygen-menu-entry-type-ed25519", "where": "new SSH key type: Ed25519"},
  {"key": "appearance.interfaceDensity", "value": "compact", "where": "Settings > Appearance > density"},
  {"key": "sidebar.showCategories", "value": false, "where": "sidebar categories"},
  {"key": "privacy.checkHibp", "value": true, "where": "Settings > Watchtower > Check for vulnerable passwords"}
]'

# shellcheck source=../../platforms/linux/pacman/onepassword.sh
source "$DOT_ROOT/platforms/linux/pacman/onepassword.sh"
# shellcheck source=../../platforms/linux/apt/onepassword.sh
source "$DOT_ROOT/platforms/linux/apt/onepassword.sh"

onepassword_packages() {
  printf '%s\n' 1password-cli 1password
}

# The desktop app's settings file (support.1password.com/settings-security).
onepassword_settings_file() {
  if is_macos; then
    printf '%s\n' "$HOME/Library/Group Containers/2BUA8C4S2C.com.1password/Library/Application Support/1Password/Data/settings/settings.json"
  else
    printf '%s\n' "$HOME/.config/1Password/settings/settings.json"
  fi
}

# onepassword_preference_differences SETTINGS: one line per preference that
# differs from ONEPASSWORD_PREFERENCES. Reads SETTINGS only.
onepassword_preference_differences() {
  # shellcheck disable=SC2016 # $wanted is a jq variable, not a shell one
  jq -r --argjson wanted "$ONEPASSWORD_PREFERENCES" '
    . as $settings
    | $wanted[] as $preference
    | (if $settings | has($preference.key) then $settings[$preference.key]
       elif $preference | has("default") then $preference.default
       else null end) as $have
    | select($have != $preference.value)
    | "\($preference.key) is \(if $have == null then "not set" else ($have | tojson) end), expected \($preference.value | tojson) (\($preference.where))"
  ' "$1"
}

# onepassword_check_preferences: warn about each preference that differs.
# Never writes settings.json and never fails: the app owns the file.
onepassword_check_preferences() {
  local settings differences line

  settings="$(onepassword_settings_file)"
  if [[ ! -f "$settings" ]]; then
    print_info "1Password has no settings file yet; sign in to the app, then run 'dot doctor --only onepassword'"
    return 0
  fi
  if ! differences="$(onepassword_preference_differences "$settings" 2>/dev/null)"; then
    print_warning "Cannot read 1Password preferences: $(pretty_path "$settings")"
    return 0
  fi
  if [[ -z "$differences" ]]; then
    print_success "1Password preferences match"
    return 0
  fi
  while IFS= read -r line; do
    print_warning "1Password: $line"
  done <<<"$differences"
  print_info "Change these in the 1Password app (onepassword://settings/security, onepassword://settings/developers); it resets edits made to settings.json"
}

component_onepassword_install() {
  case "$DOT_PACKAGE_MANAGER" in
    brew) ;;
    apt) onepassword_apt_install || return 1 ;;
    pacman) onepassword_pacman_install || return 1 ;;
    *)
      print_error "1Password requires apt or pacman on Linux"
      return 1
      ;;
  esac
  onepassword_check_preferences
}

component_onepassword_check() {
  case "$DOT_PACKAGE_MANAGER" in
    brew) ;;
    apt) onepassword_apt_check || return 1 ;;
    pacman)
      onepassword_pacman_check || return 1
      op --version >/dev/null || {
        print_error "Cannot run op --version"
        return 1
      }
      ;;
    *)
      print_error "1Password requires apt or pacman on Linux"
      return 1
      ;;
  esac
  onepassword_check_preferences
}

# op lists an account once the app is signed in and shares it with the CLI.
component_onepassword_pending() {
  local accounts

  command_exists op || return 0
  accounts="$(run_with_time_limit 10 op account list 2>/dev/null)" || return 1
  [[ -n "$accounts" ]] \
    || printf 'sign in to 1Password, then turn on Settings > Developer > Integrate with 1Password CLI\n'
}

component_onepassword_finish_on_desktop() {
  if is_macos; then
    open -a 1Password
  else
    1password >/dev/null 2>&1 &
  fi
}
