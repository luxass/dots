# shellcheck shell=bash
# Part of the rex component (rex.sh sources this file): Rex on macOS. A
# one-time app install from the appcast, then app preferences and themes.
# Rex is not in Homebrew. After the install, the app's own updater keeps it
# current; dot never launches or restarts Rex.

readonly REX_INSTALL_PATH="/Applications/Rex Beta.app"
# The Bleeding Edge (snapshot) appcast and the only place a download may come from.
readonly REX_APPCAST_URL="https://blob.superlogical.com/public/rex-app/snapshot-arm64/appcast.xml"
readonly REX_DOWNLOAD_PREFIX="https://blob.superlogical.com/public/rex-app/snapshot-arm64/"
readonly REX_TEAM_ID="AG92C3PT77"
readonly REX_BUNDLE_ID="com.superlogical.rex"
readonly REX_BUNDLED_CLI="$HOME/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex"
readonly REX_DEFAULTS_DOMAIN="com.superlogical.rex"
readonly REX_SETTINGS_FILE="$STOW_DIR/rex/.config/rex/macos-defaults.conf"

rex_macos_cli() {
  if [[ -n "${REX_BIN_DIR:-}" && -x "${REX_BIN_DIR}/rex" ]]; then
    printf '%s\n' "${REX_BIN_DIR}/rex"
  elif [[ -x "$REX_BUNDLED_CLI" ]]; then
    printf '%s\n' "$REX_BUNDLED_CLI"
  else
    return 1
  fi
}

# Print each Rex app directly inside the given directories, by bundle ID.
rex_apps_in_directories() {
  local directory app

  for directory in "$@"; do
    for app in "$directory"/*.app; do
      [[ -d "$app" ]] || continue
      [[ "$(plutil -extract CFBundleIdentifier raw -o - "$app/Contents/Info.plist" 2>/dev/null)" == "$REX_BUNDLE_ID" ]] || continue
      printf '%s\n' "$app"
    done
  done
}

rex_installed_apps() {
  rex_apps_in_directories /Applications "$HOME/Applications"
}

# Launch Services returns an empty result when no Rex app is running.
rex_app_running() {
  local app

  app="$(lsappinfo find "bundleID=$REX_BUNDLE_ID" 2>/dev/null)" || return 1
  [[ -n "$app" ]]
}

# Print "BUILD URL" for the newest appcast entry with a download.
rex_latest_release() {
  local appcast release build url

  appcast="$(curl --proto '=https' --tlsv1.2 -fsSL --connect-timeout 10 --max-time 30 "$REX_APPCAST_URL")" || return 1
  release="$(awk '
    /<sparkle:version>/ { gsub(/.*<sparkle:version>|<\/sparkle:version>.*/, ""); build = $0 }
    /<enclosure / && build != "" {
      match($0, /url="[^"]+"/)
      url = substr($0, RSTART + 5, RLENGTH - 6)
      if (best == "" || build + 0 > best + 0) { best = build; best_url = url }
      build = ""
    }
    END { if (best != "") print best, best_url }
  ' <<<"$appcast")" || return 1
  read -r build url <<<"$release"
  # Only accept a numeric build from the expected download location.
  [[ "$build" =~ ^[0-9]+$ && "$url" == "$REX_DOWNLOAD_PREFIX"*.dmg ]] || return 1
  printf '%s %s\n' "$build" "$url"
}

# rex_verify_app APP: Superlogical's signed, notarized Rex bundle.
rex_verify_app() {
  local app="$1" details

  codesign --verify --deep --strict "$app" 2>/dev/null || return 1
  details="$(codesign -dv "$app" 2>&1)" || return 1
  grep -qxF "TeamIdentifier=$REX_TEAM_ID" <<<"$details" || return 1
  grep -qxF "Identifier=$REX_BUNDLE_ID" <<<"$details" || return 1
  spctl --assess --type execute "$app" 2>/dev/null
}

# rex_install_dmg URL DEST: copy the verified app from the disk image to DEST.
rex_install_dmg() {
  local url="$1" dest="$2" work matches status=1

  [[ ! -e "$dest" && ! -L "$dest" ]] || {
    print_error "$(pretty_path "$dest") already exists; not replacing it"
    return 1
  }
  work="$(mktemp -d "${TMPDIR:-/tmp}/dot-rex.XXXXXX")" || return 1

  print_info "Downloading ${url##*/}"
  if ! curl --proto '=https' --tlsv1.2 -fL --progress-bar -o "$work/rex.dmg" "$url"; then
    print_error "Failed to download Rex"
  elif ! hdiutil attach -nobrowse -readonly -noautoopen -quiet -mountpoint "$work/mount" "$work/rex.dmg"; then
    print_error "Failed to open the Rex disk image"
  else
    matches="$(rex_apps_in_directories "$work/mount")"
    if [[ -z "$matches" ]]; then
      print_error "The Rex disk image has no app with bundle ID $REX_BUNDLE_ID"
    elif [[ "$matches" == *$'\n'* ]]; then
      print_error "The Rex disk image has more than one app with bundle ID $REX_BUNDLE_ID"
    elif ! rex_verify_app "$matches"; then
      print_error "Rex failed signature, notarization, or team checks; not installing"
    elif ditto "$matches" "$dest.new" && mv "$dest.new" "$dest"; then
      status=0
    else
      print_error "Failed to copy Rex to $(pretty_path "$dest")"
    fi
    hdiutil detach -quiet "$work/mount" || print_warning "Could not detach the Rex disk image"
  fi

  rm -rf "$work" "$dest.new"
  return "$status"
}

# Install Rex when it is missing. Existing installs update themselves.
rex_install_macos() {
  local apps app release build url

  apps="$(rex_installed_apps)"
  if [[ -n "$apps" ]]; then
    read -r app <<<"$apps"
    print_success "Rex is installed (build $(defaults read "$app/Contents/Info" CFBundleVersion 2>/dev/null || echo unknown))"
    return 0
  fi
  confirm "Install Rex (Bleeding Edge) from Superlogical?" y || {
    print_info "Skipping Rex. Installation guide: $REX_INSTALLATION_URL"
    return 0
  }
  release="$(rex_latest_release)" || {
    print_error "Could not read the Rex appcast"
    return 1
  }
  read -r build url <<<"$release"
  print_info "Installing Rex build $build"
  rex_install_dmg "$url" "$REX_INSTALL_PATH" || return 1
  print_success "Rex build $build installed"
  print_info "Launch Rex once to install its CLI, then run 'dot update --only rex'"
}

# Rex generates IDs when it imports themes. Resolve names locally, not in Git.
rex_theme_id() {
  local name="$1" appearance="$2"

  defaults export "$REX_DEFAULTS_DOMAIN" - 2>/dev/null \
    | plutil -extract 'Workspace\.customThemes' raw -o - - 2>/dev/null \
    | base64 -D \
    | jq -er --arg name "$name" --arg appearance "$appearance" '
      [.[] | select(.name == $name and .appearance == $appearance)
        | select(.id | type == "string" and startswith("custom-"))]
      | sort_by(.createdAt // 0) | last | .id // empty
    '
}

# rex_theme_appearance KEY: the appearance a theme preference selects.
rex_theme_appearance() {
  case "$1" in
    Workspace.darkThemeID) printf 'dark\n' ;;
    Workspace.lightThemeID) printf 'light\n' ;;
    *)
      print_error "The Rex theme type is only valid for lightThemeID and darkThemeID"
      return 1
      ;;
  esac
}

# Print "NAME APPEARANCE" for each tracked theme that is not imported yet.
rex_missing_themes() {
  local key type value appearance

  command_exists jq || {
    print_error "Rex theme selection requires jq; run 'dot init --only packages'"
    return 1
  }
  while read -r key type value || [[ -n "$key" ]]; do
    [[ "$type" == theme ]] || continue
    appearance="$(rex_theme_appearance "$key")" || return 1
    rex_theme_id "$value" "$appearance" >/dev/null || printf '%s %s\n' "$value" "$appearance"
  done <"$REX_SETTINGS_FILE"
}

rex_themes_ready() {
  local missing name appearance

  missing="$(rex_missing_themes)" || return 1
  [[ -z "$missing" ]] && return 0
  while read -r name appearance; do
    print_warning "Rex theme $name is not imported; run 'dot update --only rex' while Rex is running"
  done <<<"$missing"
  return 1
}

# Import missing themes through the init.lua import_* actions. Needs the
# running app with Remote Control on; the app writes the import asynchronously.
rex_import_themes() {
  local cli="$1" missing name appearance action tries

  missing="$(rex_missing_themes)" || return 1
  [[ -n "$missing" ]] || return 0
  if ! rex_app_running; then
    print_warning "Launch Rex, then run 'dot update --only rex' to import its themes"
    return 0
  fi
  if [[ "$(defaults read "$REX_DEFAULTS_DOMAIN" rex.client.remoteControl 2>/dev/null || true)" != 1 ]]; then
    print_warning "Rex Remote Control is off; cannot import themes from dot"
    return 0
  fi

  while read -r name appearance; do
    action="import_${name//-/_}"
    if ! "$cli" --autostart=false 'do' "$action" >/dev/null 2>&1; then
      print_warning "Could not import $name; run its Import action from the Rex palette"
      continue
    fi
    tries=0
    while ! rex_theme_id "$name" "$appearance" >/dev/null && [[ "$tries" -lt 10 ]]; do
      sleep 1
      tries=$((tries + 1))
    done
    if rex_theme_id "$name" "$appearance" >/dev/null; then
      print_success "Imported Rex theme $name"
    else
      print_warning "Rex did not report $name as imported yet; run 'dot update --only rex' again"
    fi
  done <<<"$missing"
}

# Back up app preferences once per run, before the first changed setting.
# The backup stays outside Git because preferences can contain private state.
REX_PREFS_BACKED_UP=false

rex_backup_prefs() {
  local backup

  [[ "$REX_PREFS_BACKED_UP" == true ]] && return 0
  REX_PREFS_BACKED_UP=true
  defaults read "$REX_DEFAULTS_DOMAIN" >/dev/null 2>&1 || return 0
  backup="$BACKUP_ROOT/$DOT_RUN_ID/rex-preferences.plist"
  mkdir -p "$(dirname "$backup")" || return 1
  defaults export "$REX_DEFAULTS_DOMAIN" "$backup" >/dev/null || return 1
  print_info "Backed up Rex preferences to $(pretty_path "$backup")"
}

# rex_apply_settings plain|theme: validate every entry, then write the plain
# preferences or the theme selections. Unimported themes are skipped.
rex_apply_settings() {
  local kind="$1" key type value current expected changed=0 skipped=0

  [[ -f "$REX_SETTINGS_FILE" ]] || {
    print_error "Rex app preferences file is missing"
    return 1
  }
  while read -r key type value || [[ -n "$key" ]]; do
    [[ -z "$key" || "$key" == \#* ]] && continue
    # Any key is allowed. Only its syntax is checked, so a typo such as "-x"
    # cannot reach defaults write as an option.
    if [[ ! "$key" =~ ^[A-Za-z][A-Za-z0-9._-]*$ ]]; then
      print_error "Invalid Rex preference key: $key"
      return 1
    fi
    case "$type" in
      string | int | float | bool | theme) ;;
      *)
        print_error "Invalid Rex preference type: $type"
        return 1
        ;;
    esac
    [[ -n "$value" ]] || {
      print_error "Rex preference $key has no value"
      return 1
    }
    if [[ "$type" == theme ]]; then
      expected="$(rex_theme_appearance "$key")" || return 1
      [[ "$kind" == theme ]] || continue
      if ! value="$(rex_theme_id "$value" "$expected")"; then
        skipped=$((skipped + 1))
        continue
      fi
      type=string
    elif [[ "$kind" == theme ]]; then
      continue
    fi
    expected="$value"
    if [[ "$type" == bool ]]; then
      case "$value" in
        true) expected=1 ;;
        false) expected=0 ;;
        *)
          print_error "Invalid boolean for Rex preference $key"
          return 1
          ;;
      esac
    fi
    current="$(defaults read "$REX_DEFAULTS_DOMAIN" "$key" 2>/dev/null || true)"
    [[ "$current" == "$expected" ]] && continue

    rex_backup_prefs || return 1
    defaults write "$REX_DEFAULTS_DOMAIN" "$key" "-$type" "$value" || {
      print_error "Failed to write Rex preference $key"
      return 1
    }
    changed=$((changed + 1))
  done <"$REX_SETTINGS_FILE"

  if [[ "$changed" -gt 0 ]]; then
    print_info "Wrote $changed Rex $kind preferences; relaunch Rex to apply them"
  elif [[ "$skipped" -eq 0 ]]; then
    print_success "Rex $kind preferences are up to date"
  fi
  if [[ "$skipped" -gt 0 ]]; then
    print_warning "Skipped $skipped Rex theme selections until their themes are imported"
  fi
}

# rex_configure_macos: check and reload init.lua, write app preferences, import
# themes, and offer terminfo and agent setup.
rex_configure_macos() {
  local cli

  if [[ -z "$(rex_installed_apps)" ]]; then
    print_info "Rex is not installed; run 'dot init --only rex' to install it"
    return 0
  fi
  if ! cli="$(rex_macos_cli)"; then
    print_warning "Launch Rex once to install its CLI, then run 'dot update --only rex'"
    return 0
  fi
  rex_require_valid_config "$cli" || return 1
  # Reload first so the theme import actions in init.lua exist.
  rex_reload_config "$cli" || return 1
  # Plain preferences turn on Remote Control, which the theme import needs.
  rex_apply_settings plain || return 1
  rex_import_themes "$cli" || return 1
  rex_apply_settings theme || return 1
  rex_setup_terminfo "$cli" || return 1
  rex_setup_agents "$cli" || return 1
}

rex_check_macos() {
  local apps cli

  apps="$(rex_installed_apps)"
  if [[ -z "$apps" ]]; then
    print_warning "Rex is not installed; run 'dot init --only rex' to install it"
    return 0
  fi
  if [[ "$apps" == *$'\n'* ]]; then
    print_warning "Multiple copies of Rex are installed:"
    printf '%s\n' "$apps" >&2
  fi
  if ! cli="$(rex_macos_cli)"; then
    print_error "Rex CLI is missing; launch Rex once, then run 'dot update --only rex'"
    return 1
  fi
  rex_require_valid_config "$cli" || return 1
  rex_themes_ready || return 1
  print_success "Rex CLI, configuration, and imported theme pair"
  rex_check_optional_setup "$cli"
}
